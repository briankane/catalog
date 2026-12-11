package main

import "strings"

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]

_install: {
	name:      "grafana-operator"
	namespace: parameter.namespace
	chart: {
		source:  "grafana-operator"
		repoURL: "https://grafana.github.io/helm-charts"
		version: parameter.version
		// The first chart without a v in its version; every value below is there from it on.
		minVersion: "5.21.1"
		// The definitions are grafana.integreatly.org/v1beta1, which major 5 serves.
		majors: [5]
	}
	// The CRDs come from the chart's templates, upgraded with it and kept by Helm's keep policy; this keeps them from
	// KubeVela's installer too.
	keepCRDs: true
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		// From templates/ rather than crds/, which Helm never upgrades.
		crds: immutable:     *false | _
		defaultResyncPeriod: *parameter.resyncPeriod | _
		serviceMonitor: enabled: *parameter.monitoring | _
		dashboard: {
			enabled: *parameter.monitoring | _
			// The label the grafana addon's Grafana loads dashboards by.
			if parameter.monitoring {labels: *{grafana_dashboard: "1"} | _}
		}
		if parameter.resources != _|_ {resources: *parameter.resources | _}
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
		if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
		if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
		if _registry != "" {global: imageRegistry: *_registry | _}
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
	}
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-grafana-operator"
			properties: clusters: [if parameter.clusters != _|_ {parameter.clusters}, ["local"]][0]
		}]
	}
}
