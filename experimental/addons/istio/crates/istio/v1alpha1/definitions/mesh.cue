import (
	"encoding/json"
	"strings"
)

mesh: {
	type:        "trait"
	description: "Puts the component's pods in the Istio mesh: in ambient mode by label, with no sidecar, or with an Envoy sidecar from a revision of the control plane, or keeps them out of it. With a waypoint, its HTTP traffic goes through that waypoint too."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps"]
		// The labels are on the pod template, so the pods roll once to take them.
		podDisruptive: true
		// A trait's status sees only its own outputs, and this one has none: it says what it asked for. Whether the pods
		// are in the mesh shows in istioctl ztunnel-config workloads (ambient), or as a second container (sidecar).
		status: {
			// parameter here is as written, without its defaults.
			customStatus: #"""
				_mode: *parameter.mode | "ambient"
				_rev: *parameter.revision | "default"
				message: [
					if _mode == "ambient" if parameter.waypoint != _|_ {"In the ambient mesh, through waypoint \(parameter.waypoint)"},
					if _mode == "ambient" {"In the ambient mesh"},
					if _mode == "sidecar" {"Sidecar from revision tag \(_rev)"},
					"Out of the mesh",
				][0]
				"""#
			details: #"""
				mode: *parameter.mode | "ambient"
				if (*parameter.mode | "ambient") == "sidecar" {
					revision: *parameter.revision | "default"
				}
				"""#
		}
	}
}

template: {
	let Sidecar = parameter.mode == "sidecar"
	let Resources = *parameter.proxyResources | {}
	let Requests = *Resources.requests | {}
	let Limits = *Resources.limits | {}

	_labels: {
		if parameter.mode == "ambient" {"istio.io/dataplane-mode": "ambient"}
		if parameter.mode == "ambient" if parameter.waypoint != _|_ {"istio.io/use-waypoint": parameter.waypoint}
		if Sidecar {
			"sidecar.istio.io/inject": "true"
			"istio.io/rev":            parameter.revision
		}
		if parameter.mode == "none" {
			"istio.io/dataplane-mode": "none"
			"sidecar.istio.io/inject": "false"
		}
	}
	// Istio's per-pod settings for the sidecar.
	_annotations: {
		if Sidecar {
			if Requests.cpu != _|_ {"sidecar.istio.io/proxyCPU": "\(Requests.cpu)"}
			if Requests.memory != _|_ {"sidecar.istio.io/proxyMemory": Requests.memory}
			if Limits.cpu != _|_ {"sidecar.istio.io/proxyCPULimit": "\(Limits.cpu)"}
			if Limits.memory != _|_ {"sidecar.istio.io/proxyMemoryLimit": Limits.memory}
			if parameter.excludeInboundPorts != _|_ {"traffic.sidecar.istio.io/excludeInboundPorts": strings.Join([for p in parameter.excludeInboundPorts {"\(p)"}], ",")}
			if parameter.excludeOutboundPorts != _|_ {"traffic.sidecar.istio.io/excludeOutboundPorts": strings.Join([for p in parameter.excludeOutboundPorts {"\(p)"}], ",")}
			if parameter.holdApplicationUntilProxyStarts {"proxy.istio.io/config": json.Marshal({holdApplicationUntilProxyStarts: true})}
		}
	}

	patch: spec: template: metadata: {
		labels: _labels
		if len(_annotations) > 0 {annotations: _annotations}
	}
	// KubeVela's webservice exposes its ports through this Service; traffic to a Service uses a waypoint only when the
	// Service says so. A component without it is left as it is.
	if parameter.mode == "ambient" if parameter.waypoint != _|_ {
		patchOutputs: webserviceExpose: metadata: labels: "istio.io/use-waypoint": parameter.waypoint
	}

	errs: [
		if parameter.waypoint != _|_ if parameter.mode != "ambient" {"waypoint needs mode ambient: sidecars take their HTTP rules themselves"},
		if parameter.revision != "default" if !Sidecar {"revision picks the control plane a sidecar comes from: set mode sidecar. Ambient pods follow ztunnel, and a waypoint takes its revision on the waypoint component"},
		for f in ["proxyResources", "excludeInboundPorts", "excludeOutboundPorts"] if parameter[f] != _|_ if !Sidecar {"\(f) applies to sidecars: set mode sidecar"},
		if parameter.holdApplicationUntilProxyStarts if !Sidecar {"holdApplicationUntilProxyStarts applies to sidecars: set mode sidecar"},
	]

	parameter: {
		// +usage=How the pods join the mesh. ambient: by label, carried by ztunnel on each node, with no sidecar; needs the addon's dataPlane ambient. sidecar: an Envoy sidecar injected into each pod, in either data plane. none: out of the mesh, whatever the namespace's labels say. Match it to the addon's dataPlane: an ambient pod on a sidecar-only install is simply outside the mesh
		// +ui:label=Mode
		// +ui:optionLabel=ambient:Ambient
		// +ui:optionLabel=sidecar:Sidecar
		// +ui:optionLabel=none:None
		mode: *"ambient" | "sidecar" | "none"
		// +usage=The revision tag the sidecar comes from: default, or canary while the addon runs a canary control plane. Pods move on their next restart
		// +ui:label=Revision
		// +ui:optionLabel=default:Default
		// +ui:optionLabel=canary:Canary
		// +ui:showWhen=mode == "sidecar"
		revision: *"default" | "canary"
		// +usage=A waypoint, by name in the component's namespace, to send the component's traffic through, for HTTP rules such as an authorization-policy at waypoint. Labels the pods and the component's Service. Ambient mode only
		// +ui:label=Waypoint
		// +ui:placeholder=shop-waypoint
		// +ui:showWhen=mode == "ambient"
		waypoint?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=CPU and memory for the sidecar, over the mesh's default
		// +ui:advanced
		// +ui:label=Sidecar Resources
		// +ui:showWhen=mode == "sidecar"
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
		// +usage=Container ports whose incoming traffic skips the sidecar, such as a metrics port scraped from outside the mesh
		// +ui:advanced
		// +ui:label=Exclude Inbound Ports
		// +ui:showWhen=mode == "sidecar"
		excludeInboundPorts?: [...int & >=1 & <=65535]
		// +usage=Ports whose outgoing traffic skips the sidecar, such as a database that isn't in the mesh
		// +ui:advanced
		// +ui:label=Exclude Outbound Ports
		// +ui:showWhen=mode == "sidecar"
		excludeOutboundPorts?: [...int & >=1 & <=65535]
		// +usage=Start the application only once its sidecar is ready, for an application that makes requests as soon as it starts
		// +ui:advanced
		// +ui:label=Hold Application Until Proxy Starts
		// +ui:showWhen=mode == "sidecar"
		holdApplicationUntilProxyStarts: *false | bool
	}
}
