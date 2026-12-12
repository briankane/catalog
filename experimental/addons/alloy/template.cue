package main

import "strings"

_verbs: ["get", "list", "watch"]
_nodes: {apiGroups: [""], resources: ["nodes"], verbs: _verbs}

// Where the agent keeps log positions and its write-ahead log, on each node, so a restart neither loses nor repeats
// lines. Named for the namespace, so two Alloys on a node never share it.
_state: {name: "alloy-state", path: "/var/lib/alloy"}

// The cluster's name, which every signal is labelled with, from the ConfigMap the addon writes on each cluster it
// names. Optional, so Alloy starts without it.
_clusterEnv: {name: "CLUSTER_NAME", valueFrom: configMapKeyRef: {name: "alloy-cluster", key: "name", optional: true}}

// Pod settings both releases take, under the chart's controller.
_pods: {
	if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
	if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
	if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
	if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
}

_global: image: {
	if parameter.imageRegistry != _|_ {registry: *strings.TrimSuffix(parameter.imageRegistry, "/") | _}
	if parameter.imagePullSecrets != _|_ {pullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
}

// The agent on every node. Root, with every capability dropped, reads the node's pod logs, which are root's and 0640.
_agent: {
	crds: create: *false | _
	global: _global
	alloy: {
		configMap: content: *_alloyConfig | _
		// PodLogs and monitors are shared between the agents; files and profiles stay on their own node.
		clustering: enabled: *true | _
		enableReporting: *false | _
		storagePath:     *_state.path | _
		mounts: {
			varlog: *(parameter.logs.collect == "all") | _
			extra: *[{name: _state.name, mountPath: _state.path}] | _
		}
		securityContext: *{
			runAsUser:                0
			allowPrivilegeEscalation: false
			capabilities: drop: ["ALL"]
			seccompProfile: type: "RuntimeDefault"
		} | _
		extraEnv: *[_clusterEnv, for e in (_sinkEnv & {_for: {for s, a in _sinks if s != "loki" || parameter.logs.collect != "off" {"\(s)": a}}}).out {e}] | _
		if parameter.traces != _|_ {
			extraPorts: *[
				{name: "otlp-grpc", port: 4317, targetPort: 4317, protocol: "TCP"},
				{name: "otlp-http", port: 4318, targetPort: 4318, protocol: "TCP"},
			] | _
		}
		if parameter.resources != _|_ {resources: *parameter.resources | _}
	}
	controller: {
		type: *"daemonset" | _
		// Pods read their cluster's name as they start, so naming clusters rolls them.
		if len(_named) > 0 {podAnnotations: "alloy.addons.oam.dev/clusters": *strings.Join(_named, ",") | _}
		volumes: extra: *[{name: _state.name, hostPath: {path: "\(_state.path)-\(parameter.namespace)", type: "DirectoryOrCreate"}}] | _
		_pods
	}
	// What the generated config reads, and nothing else: the chart's own rules read every Secret and ConfigMap.
	rbac: {
		rules: *[
			{apiGroups: [""], resources: ["pods", "namespaces"], verbs: _verbs},
			if parameter.logs.collect == "selected" {apiGroups: [""], resources: ["pods/log"], verbs: _verbs},
			if parameter.logs.collect == "selected" {apiGroups: ["monitoring.grafana.com"], resources: ["podlogs"], verbs: _verbs},
			if parameter.traces != _|_ {apiGroups: ["apps"], resources: ["replicasets"], verbs: _verbs},
			if parameter.metrics != _|_ {apiGroups: ["", "discovery.k8s.io"], resources: ["endpoints", "endpointslices", "services"], verbs: _verbs},
			if parameter.metrics != _|_ {apiGroups: ["monitoring.coreos.com"], resources: ["servicemonitors", "podmonitors"], verbs: _verbs},
		] | _
		// The chart renders an empty list here as broken YAML, so it holds the one cluster-scoped read discovery uses.
		clusterRules: *[_nodes] | _
	}
	// An app's OTLP reaches the agent on its own node.
	service: internalTrafficPolicy: *[if parameter.traces != _|_ {"Local"}, "Cluster"][0] | _
	serviceMonitor: enabled: *parameter.monitoring | _
}

// One replica watching every event on the cluster: a second would send each event twice.
_events: {
	crds: create: *false | _
	global: _global
	alloy: {
		configMap: content: *_eventsConfig | _
		clustering: enabled: *false | _
		enableReporting: *false | _
		mounts: varlog: *false | _
		securityContext: *{
			runAsNonRoot:             true
			runAsUser:                473
			allowPrivilegeEscalation: false
			capabilities: drop: ["ALL"]
			seccompProfile: type: "RuntimeDefault"
		} | _
		extraEnv: *[_clusterEnv, for e in (_sinkEnv & {_for: {if _sinks.loki != _|_ {loki: _sinks.loki}}}).out {e}] | _
		resources: *{requests: {cpu: "10m", memory: "64Mi"}} | _
	}
	controller: {
		type:     *"deployment" | _
		replicas: *1 | _
		if len(_named) > 0 {podAnnotations: "alloy.addons.oam.dev/clusters": *strings.Join(_named, ",") | _}
		updateStrategy: type: *"Recreate" | _
		_pods
	}
	rbac: {
		rules: *[{apiGroups: [""], resources: ["events"], verbs: _verbs}] | _
		clusterRules: *[_nodes] | _
	}
	serviceMonitor: enabled: *parameter.monitoring | _
}

// The clusters the addon names, each given its name for the cluster label.
_named: [if parameter.clusters != _|_ for c in parameter.clusters {c}]

// Alloy's log tailing is refused beside the vector addon's, ahead of the charts.
_vectorCheck: [if parameter.logs.collect != "off" {
	name: "vector-check"
	type: "alloy-vector-check"
	properties: collect: parameter.logs.collect
}]

_install: {
	// The CRDs the charts install, for the owners check to read by name.
	crdNames: [
		"podlogs.monitoring.grafana.com",
	]

	name:      "alloy"
	namespace: parameter.namespace
	chart: {
		source:  "alloy"
		repoURL: "https://grafana.github.io/helm-charts"
		version: parameter.version
		// The first chart on Alloy v1.12.0, the first to keep a PodLogs' discovered labels for the namespace check.
		minVersion: "1.5.0"
	}
	// The chart's crds/ never install: the CRDs Job applies the PodLogs CRD on every installer.
	crdJob: urls: ["\(strings.TrimSuffix(parameter.crdsURL, "/"))/helm-chart/\(parameter.version)/operations/helm/charts/alloy/charts/crds/crds/monitoring.grafana.com_podlogs.yaml"]
	charts: [
		{name: "alloy", values: _agent},
		if parameter.events {name: "alloy-events", source: "alloy", values: _events},
	]
	// The charts deploy with the addon's own components alone: each cluster's name goes to it in a step of its own.
	topologies: ["deploy-alloy"]
	deploySteps: [
		for s in _vectorCheck {s},
		for c in _named {name: "cluster-name-\(c)", type: "deploy", properties: policies: ["alloy-cluster-\(c)-only", "alloy-cluster-\(c)"]},
		{name: "deploy", type: "deploy", properties: policies: ["alloy-components", "deploy-alloy"]},
	]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _install.components {c},
			if parameter.chartInstall for c in _named {
				name: "alloy-cluster-\(c)"
				type: "k8s-objects"
				properties: objects: [{
					apiVersion: "v1"
					kind:       "Namespace"
					metadata: name: parameter.namespace
				}, {
					apiVersion: "v1"
					kind:       "ConfigMap"
					metadata: {name: "alloy-cluster", namespace: parameter.namespace}
					data: name: c
				}]
			},
		]
		policies: [
			for p in _install.policies {p},
			{
				type: "topology"
				name: "deploy-alloy"
				properties: {
					if parameter.clusters != _|_ {clusters: parameter.clusters}
					if parameter.clusters == _|_ {clusterLabelSelector: {}}
				}
			},
			if parameter.chartInstall {
				name: "alloy-components"
				type: "override"
				properties: selector: [for c in output.spec.components if !strings.HasPrefix(c.name, "alloy-cluster-") {c.name}]
			},
			if parameter.chartInstall for c in _named {
				type: "topology"
				name: "alloy-cluster-\(c)"
				properties: clusters: [c]
			},
			if parameter.chartInstall for c in _named {
				type: "override"
				name: "alloy-cluster-\(c)-only"
				properties: selector: ["alloy-cluster-\(c)"]
			},
			// The ConfigMap needs the namespace ahead of the charts. It may be there already, made by an installer or
			// shared with another addon, so it is taken over or shared, and never deleted with the addon.
			for p in [{type: "take-over", name: "alloy-namespace-take-over"}, {type: "shared-resource", name: "alloy-namespace-shared"}]
			if parameter.chartInstall if len(_named) > 0 {
				p
				properties: rules: [{selector: resourceTypes: ["Namespace"]}]
			},
			if parameter.chartInstall if len(_named) > 0 {
				type: "garbage-collect"
				name: "alloy-namespace-keep"
				properties: rules: [{selector: resourceTypes: ["Namespace"], strategy: "never"}]
			},
		]
	}
}
