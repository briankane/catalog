import (
	"list"
	"strings"
)

mesh: {
	type:        "trait"
	description: "Puts the component's pods in the Linkerd mesh, with a proxy injected into each that gives them mutual TLS, metrics and policy, or keeps them out of it. Ingress mode is for a gateway's own pods."
	attributes: {
		// Each kind is listed, as the patch must know where its pod templates are.
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "jobs.batch", "cronjobs.batch", "rayclusters.ray.io", "rayjobs.ray.io", "rayservices.ray.io"]
		// One mesh per workload: a pod in both would carry two proxies fighting over its traffic.
		conflictsWith: ["istio-v1alpha1-mesh"]
		// The annotations are on the pod template, so the pods roll once to take them.
		podDisruptive: true
		// A trait's status sees only its own outputs, and this one has none: it says what it asked for. Whether a pod
		// has its proxy shows as a second container (linkerd check --proxy says more).
		status: {
			// parameter here is as written, without its defaults.
			customStatus: #"""
				_inject: *parameter.inject | "enabled"
				message: [
					if _inject == "ingress" {"In the mesh in ingress mode: each pod gets a Linkerd proxy that routes by request"},
					if _inject == "disabled" {"Out of the mesh: no proxy is injected"},
					"In the mesh: each pod gets a Linkerd proxy on its next start",
				][0]
				"""#
			details: #"""
				inject: *parameter.inject | "enabled"
				"""#
		}
	}
}

template: {
	let Resources = *parameter.proxyResources | {}
	let Requests = *Resources.requests | {}
	let Limits = *Resources.limits | {}
	let Ports = {
		in: [...]
		out: strings.Join([for p in in {"\(p)"}], ",")
	}

	// Linkerd's per-pod settings for its proxy.
	_annotations: {
		"linkerd.io/inject": parameter.inject
		if parameter.inject != "disabled" {
			if Requests.cpu != _|_ {"config.linkerd.io/proxy-cpu-request": "\(Requests.cpu)"}
			if Requests.memory != _|_ {"config.linkerd.io/proxy-memory-request": Requests.memory}
			if Limits.cpu != _|_ {"config.linkerd.io/proxy-cpu-limit": "\(Limits.cpu)"}
			if Limits.memory != _|_ {"config.linkerd.io/proxy-memory-limit": Limits.memory}
			if parameter.opaquePorts != _|_ {"config.linkerd.io/opaque-ports": (Ports & {in: parameter.opaquePorts}).out}
			if parameter.skipInboundPorts != _|_ {"config.linkerd.io/skip-inbound-ports": (Ports & {in: parameter.skipInboundPorts}).out}
			if parameter.skipOutboundPorts != _|_ {"config.linkerd.io/skip-outbound-ports": (Ports & {in: parameter.skipOutboundPorts}).out}
			if parameter.defaultInboundPolicy != _|_ {"config.linkerd.io/default-inbound-policy": parameter.defaultInboundPolicy}
			if parameter.logLevel != _|_ {"config.linkerd.io/proxy-log-level": parameter.logLevel}
		}
	}

	// A Ray cluster's pods are its head's and each worker group's. KubeVela applies a custom resource as a JSON merge
	// patch, so workerGroupSpecs replaces the live list: the patch names every rendered group, merged by groupName.
	// A RayJob's submitter Job is KubeRay's own unless the RayJob gives its whole pod template, so it stays out.
	#RayCluster: {
		in: {...}
		out: {
			headGroupSpec: template: metadata: annotations: _annotations
			if in.workerGroupSpecs != _|_ {
				// +patchKey=groupName
				workerGroupSpecs: [for g in in.workerGroupSpecs {groupName: g.groupName, template: metadata: annotations: _annotations}]
			}
		}
	}

	let Kind = context.output.kind
	patch: {
		// A CronJob's pods are under its job template.
		if Kind == "CronJob" {
			spec: jobTemplate: spec: template: metadata: annotations: _annotations
		}
		if Kind == "RayCluster" {
			spec: (#RayCluster & {in: context.output.spec}).out
		}
		if Kind == "RayJob" {
			spec: rayClusterSpec: (#RayCluster & {in: context.output.spec.rayClusterSpec}).out
		}
		if Kind == "RayService" {
			spec: rayClusterConfig: (#RayCluster & {in: context.output.spec.rayClusterConfig}).out
		}
		if !list.Contains(["CronJob", "RayCluster", "RayJob", "RayService"], Kind) {
			spec: template: metadata: annotations: _annotations
		}
	}

	errs: [
		for f in ["proxyResources", "opaquePorts", "skipInboundPorts", "skipOutboundPorts", "defaultInboundPolicy", "logLevel"] if parameter[f] != _|_ if parameter.inject == "disabled" {
			"\(f) applies to an injected proxy: set inject to enabled or ingress"
		},
	]

	parameter: {
		// +usage=How the pods join the mesh. enabled: a Linkerd proxy is injected into each pod. ingress: the same, in Linkerd's ingress mode, for a gateway's or ingress controller's own pods, which routes each request by its Host header. disabled: out of the mesh, whatever the namespace's linkerd.io/inject annotation says
		// +ui:label=Inject
		// +ui:optionLabel=enabled:Enabled
		// +ui:optionLabel=ingress:Ingress Mode
		// +ui:optionLabel=disabled:Disabled
		inject: *"enabled" | "ingress" | "disabled"
		// +usage=CPU and memory for each pod's proxy, over the mesh's default
		// +ui:advanced
		// +ui:label=Proxy Resources
		// +ui:showWhen=inject != "disabled"
		proxyResources?: {
			// +usage=What it is guaranteed
			// +ui:label=Requests
			requests?: {
				// +usage=CPU, in cores (0.5) or millicores (500m)
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
			// +usage=The most it may use
			// +ui:label=Limits
			limits?: {
				// +usage=CPU, in cores (0.5) or millicores (500m)
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
		}
		// +usage=Ports whose traffic the proxy passes on without reading it, for protocols where the server speaks first, such as MySQL, PostgreSQL or Redis. Still encrypted with mutual TLS
		// +ui:advanced
		// +ui:label=Opaque Ports
		// +ui:showWhen=inject != "disabled"
		opaquePorts?: [...int & >=1 & <=65535]
		// +usage=Ports whose incoming traffic skips the proxy altogether, such as a metrics port scraped from outside the mesh. No mutual TLS or policy on them
		// +ui:advanced
		// +ui:label=Skip Inbound Ports
		// +ui:showWhen=inject != "disabled"
		skipInboundPorts?: [...int & >=1 & <=65535]
		// +usage=Ports whose outgoing traffic skips the proxy altogether, such as a database outside the mesh
		// +ui:advanced
		// +ui:label=Skip Outbound Ports
		// +ui:showWhen=inject != "disabled"
		skipOutboundPorts?: [...int & >=1 & <=65535]
		// +usage=What these pods accept on a port no authorization covers, over the mesh's default (the addon's defaultInboundPolicy). all-unauthenticated: anything. all-authenticated: meshed callers only. cluster-unauthenticated and cluster-authenticated: the same, from the cluster's own networks only. deny: nothing. audit: anything, logging what deny would refuse
		// +ui:advanced
		// +ui:label=Default Inbound Policy
		// +ui:optionLabel=all-unauthenticated:All, Unauthenticated
		// +ui:optionLabel=all-authenticated:All, Meshed Only
		// +ui:optionLabel=cluster-unauthenticated:Cluster, Unauthenticated
		// +ui:optionLabel=cluster-authenticated:Cluster, Meshed Only
		// +ui:optionLabel=deny:Deny
		// +ui:optionLabel=audit:Audit
		// +ui:showWhen=inject != "disabled"
		defaultInboundPolicy?: "all-unauthenticated" | "all-authenticated" | "cluster-unauthenticated" | "cluster-authenticated" | "deny" | "audit"
		// +usage=The proxy's log level, as Linkerd reads it, such as warn,linkerd=debug. Default: warn,linkerd=info
		// +ui:advanced
		// +ui:label=Proxy Log Level
		// +ui:placeholder=warn,linkerd=info
		// +ui:showWhen=inject != "disabled"
		logLevel?: =~"^[a-z]"
	}
}
