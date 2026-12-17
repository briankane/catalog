package main

import (
	"list"
	"strings"
)

// The topology policy placing kube-state-metrics: every cluster, or those named.
_topology: "deploy-kube-state-metrics"

// 0.3.x's image, a repository and tag, mapped onto the chart's registry and repository. Bitnami's builds, 0.3.x's
// default among them (gone from Docker Hub), carry tags the chart doesn't use, so they mean the chart's own image. A
// first segment with a dot or a port, or localhost, is a registry; with none it is Docker Hub's.
_legacyImage: {
	if parameter.image != _|_ {
		let Ref = strings.Split(strings.Split(parameter.image, "@")[0], "/")
		let Last = strings.Split(Ref[len(Ref)-1], ":")[0]
		let Path = [for i, s in Ref if i < len(Ref)-1 {s}, Last]
		let Hosted = len(Path) > 1 && (Path[0] =~ "[.:]" || Path[0] == "localhost")
		let Repo = [if !Hosted && len(Path) == 1 {"library/\(Last)"}, strings.Join([for i, s in Path if !Hosted || i > 0 {s}], "/")][0]
		if Repo !~ "(^|/)bitnami(legacy)?/kube-state-metrics$" {
			registry: [if Hosted {Path[0]}, "docker.io"][0]
			repository: Repo
		}
	}
}
_registry: [
	if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")},
	if _legacyImage.registry != _|_ {_legacyImage.registry},
	"",
][0]

// 0.3.x's cpu and memory each set the request and the limit, as its resource trait did.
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
	{requests: {cpu: "10m", memory: "64Mi"}},
][0]

// The object labels carried on each kind's kube_<kind>_labels series: KubeVela's Application labels on the workloads,
// then those labels names, one entry per kind, each label once.
_appKinds: ["deployments", "statefulsets", "daemonsets", "jobs", "cronjobs", "pods"]
_appLabels: ["app.oam.dev/name", "app.oam.dev/namespace", "app.oam.dev/component"]
_extra: [if parameter.labels != _|_ for l in parameter.labels {l}]
_kinds: [
	if parameter.applicationLabels for k in _appKinds {k},
	for i, l in _extra if !(parameter.applicationLabels && list.Contains(_appKinds, l.kind)) if !list.Contains([for x in list.Slice(_extra, 0, i) {x.kind}], l.kind) {l.kind},
]
_allowlist: [for k in _kinds {
	let Names = [
		if parameter.applicationLabels if list.Contains(_appKinds, k) for n in _appLabels {n},
		for l in _extra if l.kind == k for n in l.names {n},
	]
	let Unique = [for i, n in Names if !list.Contains(list.Slice(Names, 0, i), n) {n}]
	"\(k)=[\(strings.Join(Unique, ","))]"
}]

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
_problems: [
	if parameter.resources != _|_ if parameter.cpu != _|_ || parameter.memory != _|_ {
		"cpu and memory are 0.3.x's, and resources replaces them: set resources alone"
	},
	for l in _extra for n in l.names if n == "*" {
		"labels: \(l.kind) names *, which carries every label of every \(l.kind) object, a series label each, and kube-state-metrics warns of its cost: name the labels"
	},
	for l in _extra for n in l.names if n !~ "^([a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*/)?[A-Za-z0-9]([-A-Za-z0-9_.]*[A-Za-z0-9])?$" if n != "*" {
		"labels: \(n) on \(l.kind) is not a label name, such as team or app.kubernetes.io/part-of"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

_install: {
	// The chart installs no CRDs.
	crdNames: []
	keepCRDs: false

	name:      "kube-state-metrics"
	namespace: parameter.namespace
	chart: {
		source:  "kube-state-metrics"
		repoURL: "https://prometheus-community.github.io/helm-charts"
		version: parameter.version
		// The first chart whose values the parameters below are checked against.
		minVersion: "9.0.0"
		// A new major comes through an addon release, once the values below are checked against it.
		majors: [9]
	}
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		// 0.3.x's names, so kube-state-metrics.<namespace>:8080 still answers.
		fullnameOverride: *"kube-state-metrics" | _
		image: {
			pullPolicy: *parameter.imagePullPolicy | _
			if _registry != "" {registry: *_registry | _}
			if _legacyImage.repository != _|_ {repository: *_legacyImage.repository | _}
		}
		if _registry != "" {kubeRBACProxy: image: registry: *_registry | _}
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
		prometheusScrape: *!parameter.monitoring | _
		if !parameter.monitoring {
			service: annotations: *{"prometheus.io/port": "8080", "prometheus.io/path": "/metrics"} | _
		}
		prometheus: monitor: {
			enabled: *parameter.monitoring | _
			// Its series carry the namespace, pod and container they describe, not kube-state-metrics' own.
			if parameter.monitoring {honorLabels: *true | _}
		}
		// The chart's ClusterRole is built from the collectors left on, so without Secrets it can't read them.
		if !parameter.secretMetrics {collectorsExclude: *["secrets"] | _}
		if len(_allowlist) > 0 {metricLabelsAllowlist: *_allowlist | _}
		if parameter.namespaces != _|_ {namespaces: *strings.Join(parameter.namespaces, ",") | _}
		resources: *_resources | _
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
		if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
		if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
	}
	topologies: [_topology]
}

_migrate: {
	topology: _topology
	// The migrations clear what 0.3.x ran with no chart.
	from: major: 0
	access: [
		{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["kube-state-metrics"], verbs: ["get", "delete"]},
		{apiGroups: [""], resources: ["services", "serviceaccounts"], resourceNames: ["kube-state-metrics"], verbs: ["get", "delete"]},
	]
	// Nothing is lost clearing 0.3.x's kube-state-metrics, so the upgrade runs it unasked; migration.clear-0x=false
	// skips it.
	if _migrate.fromEarlier {_params: enabled: true}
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
		}, {
			// 0.3.x's namespace, which grafana and loki may share: orphaned, never deleted. Orphan, not strategy never:
			// a strategy is fixed when a resource is dispatched, so only propagation is read at deletion.
			type: "garbage-collect"
			name: "kube-state-metrics-keep-0x"
			properties: rules: [{
				selector: componentNames: ["addon-kube-state-metrics-ns"]
				propagation: "orphan"
			}]
		}]
	}
}
