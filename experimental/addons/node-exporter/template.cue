package main

import "strings"

// The topology policy placing node-exporter: every cluster, or those named.
_topology: "deploy-node-exporter"

// 0.3.0's image, a repository with no tag, mapped onto the chart's registry and repository: its default means the
// chart's own. A first segment with a dot or a port, or localhost, is a registry; with none it is Docker Hub's.
_legacyImage: {
	if parameter.image != _|_ if parameter.image != "quay.io/prometheus/node-exporter" {
		let Ref = strings.Split(strings.Split(parameter.image, "@")[0], "/")
		let Last = strings.Split(Ref[len(Ref)-1], ":")[0]
		let Path = [for i, s in Ref if i < len(Ref)-1 {s}, Last]
		let Hosted = len(Path) > 1 && (Path[0] =~ "[.:]" || Path[0] == "localhost")
		registry: [if Hosted {Path[0]}, "docker.io"][0]
		repository: [if !Hosted && len(Path) == 1 {"library/\(Last)"}, strings.Join([for i, s in Path if !Hosted || i > 0 {s}], "/")][0]
	}
}
_registry: [
	if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")},
	if _legacyImage.registry != _|_ {_legacyImage.registry},
	"",
][0]

// 0.3.0's cpu and memory each set the request and the limit, as its resource trait did.
_legacyResources: {
	if parameter.cpu != _|_ {
		requests: cpu: parameter.cpu
		limits: cpu:   parameter.cpu
	}
	if parameter.memory != _|_ {
		requests: memory: parameter.memory
		limits: memory:   parameter.memory
	}
}
_resources: [
	if parameter.resources != _|_ {parameter.resources},
	if parameter.cpu != _|_ || parameter.memory != _|_ {_legacyResources},
	{requests: {cpu: "10m", memory: "32Mi"}, limits: memory: "64Mi"},
][0]

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
_problems: [
	if parameter.resources != _|_ if parameter.cpu != _|_ || parameter.memory != _|_ {
		"cpu and memory are 0.3.0's, and resources replaces them: set resources alone"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

// The job every series carries on a ServiceMonitor, as kube-prometheus-stack names it, so its rules and dashboards read them.
_job: {jobLabel: "node-exporter"}

_install: {
	// The chart installs no CRDs.
	crdNames: []
	keepCRDs: false

	name:      "node-exporter"
	namespace: parameter.namespace
	chart: {
		source:  "prometheus-node-exporter"
		repoURL: "https://prometheus-community.github.io/helm-charts"
		version: parameter.version
		// The first chart whose extraArgs add to the default flags rather than replace them.
		minVersion: "6.0.0"
		// A new major comes through an addon release, once the values below are checked against it.
		majors: [6]
	}
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		// 0.3.0's names, so node-exporter.<namespace>:9100 still answers.
		fullnameOverride: *"node-exporter" | _
		image: {
			distroless: *true | _
			pullPolicy: *parameter.imagePullPolicy | _
			if _registry != "" {registry: *_registry | _}
			if _legacyImage.repository != _|_ {repository: *_legacyImage.repository | _}
		}
		if _registry != "" {kubeRBACProxy: image: registry: *_registry | _}
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
		hostNetwork: *parameter.hostNetwork | _
		service: {
			port:       *parameter.port | _
			targetPort: *parameter.port | _
			labels:     *_job | _
			if !parameter.monitoring {
				annotations: *{"prometheus.io/port": "\(parameter.port)", "prometheus.io/path": "/metrics"} | _
			}
		}
		podLabels:        *_job | _
		prometheusScrape: *!parameter.monitoring | _
		prometheus: monitor: {
			enabled: *parameter.monitoring | _
			if parameter.monitoring {jobLabel: *"jobLabel" | _}
		}
		if parameter.args != _|_ {extraArgs: *parameter.args | _}
		resources:   *_resources | _
		tolerations: *[if parameter.tolerations != _|_ {parameter.tolerations}, [{operator: "Exists"}]][0] | _
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
		if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
	}
	topologies: [_topology]
}

// The guard and its clean-up go first on every install; an upgrade from 0.3.0 runs its migrations after them in
// place of the deploy.
if !_migrate.run {
	_install: deploySteps: [for s in _migrate.guardSteps {s}, {
		name: "deploy"
		type: "deploy"
		properties: policies: ["node-exporter-components", _topology]
	}]
}

_migrate: {
	topology: _topology
	// The migrations clear what 0.3.0 ran with no chart.
	from: major: 0
	access: [
		{apiGroups: ["apps"], resources: ["daemonsets"], resourceNames: ["node-exporter"], verbs: ["get", "delete"]},
		{apiGroups: [""], resources: ["services"], resourceNames: ["node-exporter"], verbs: ["get", "delete"]},
	]
	// Nothing is lost clearing 0.3.0's exporter, so the upgrade runs it unasked; migration.clear-0x=false skips it.
	if _migrate.fromEarlier {_params: enabled: true}
	// On the host network, port-check refuses where another DaemonSet takes the port on the nodes, on every cluster.
	// It lists DaemonSets, every namespace's, and may do nothing else.
	if parameter.hostNetwork {
		guard: {
			access: [{apiGroups: ["apps"], resources: ["daemonsets"], verbs: ["list"]}]
			context: port: parameter.port
		}
	}
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, for c in _migrate.components {c}]
		if _migrate.run {
			workflow: steps: _migrate.steps
		}
		policies: [for p in _install.policies {p}, for p in _migrate.policies {p}, {
			type: "topology"
			name: _topology
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}, if parameter.chartInstall && !_migrate.run {
			type: "override"
			name: "node-exporter-components"
			properties: selector: [for c in _install.components {c.name}]
		}, {
			// 0.3.0's namespace, which grafana and loki may share: orphaned, never deleted. Orphan, not strategy never:
			// a strategy is fixed when a resource is dispatched, so only propagation is read at deletion.
			type: "garbage-collect"
			name: "node-exporter-keep-0x"
			properties: rules: [{
				selector: componentNames: ["addon-node-exporter-ns"]
				propagation: "orphan"
			}]
		}]
	}
}
