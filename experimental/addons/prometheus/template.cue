package main

import "strings"

// The Prometheus operator's CRDs, as the chart ships them in its crds subchart, the same ten from 60.0.0 on.
_crdFiles: ["alertmanagerconfigs", "alertmanagers", "podmonitors", "probes", "prometheusagents", "prometheuses", "prometheusrules", "scrapeconfigs", "servicemonitors", "thanosrulers"]

// The kinds Prometheus picks up, by the chart's prefix for each selector.
_selectors: ["serviceMonitor", "podMonitor", "probe", "scrapeConfig", "rule"]

// Where the operator, Prometheus, Alertmanager and the subcharts take their pod settings.
_pods: {
	if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
	if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
	if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
	if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
}

if parameter.highAvailability if parameter.replicas < 2 {
	_refuseHA: "highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one Prometheus blocks every node drain": true & false
}

_install: {
	// The CRDs the charts install, for the owners check to read by name.
	crdNames: [
		"alertmanagerconfigs.monitoring.coreos.com",
		"alertmanagers.monitoring.coreos.com",
		"podmonitors.monitoring.coreos.com",
		"probes.monitoring.coreos.com",
		"prometheusagents.monitoring.coreos.com",
		"prometheuses.monitoring.coreos.com",
		"prometheusrules.monitoring.coreos.com",
		"scrapeconfigs.monitoring.coreos.com",
		"servicemonitors.monitoring.coreos.com",
		"thanosrulers.monitoring.coreos.com",
	]

	name:      "prometheus"
	namespace: parameter.namespace
	chart: {
		source:  "kube-prometheus-stack"
		repoURL: "https://prometheus-community.github.io/helm-charts"
		version: parameter.version
		// The first chart with prometheusOperator.featureGates, which turns on the status the definitions' health reads.
		minVersion: "88.0.0"
	}
	// The chart's crds/ never install: the CRDs Job applies them on every installer.
	keepCRDs: true
	crdJob: urls: [for f in _crdFiles {"\(strings.TrimSuffix(parameter.crdsURL, "/"))/kube-prometheus-stack-\(parameter.version)/charts/kube-prometheus-stack/charts/crds/crds/crd-\(f).yaml"}]
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		// Names the objects prometheus-operator, prometheus-prometheus and prometheus-alertmanager, which the endpoint
		// source reads.
		fullnameOverride:                   *"prometheus" | _
		cleanPrometheusOperatorObjectNames: *true | _
		crds: enabled: *false | _
		global: {
			if parameter.imageRegistry != _|_ {imageRegistry: *strings.TrimSuffix(parameter.imageRegistry, "/") | _}
			if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
		}
		prometheusOperator: {
			// Gives every monitor and rule a status saying which Prometheus took it, which the definitions' health reads.
			featureGates: StatusForConfigurationResources: *true | _
			podDisruptionBudget: enabled: *parameter.highAvailability | _
			_pods
		}
		prometheus: {
			podDisruptionBudget: enabled: *parameter.highAvailability | _
			prometheusSpec: {
				replicas:  *parameter.replicas | _
				retention: *parameter.retention | _
				if parameter.retentionSize != _|_ {retentionSize: *parameter.retentionSize | _}
				if parameter.storage != _|_ {
					storageSpec: *{volumeClaimTemplate: spec: {
						accessModes: ["ReadWriteOnce"]
						resources: requests: storage: parameter.storage.size
						if parameter.storage.storageClassName != _|_ {storageClassName: parameter.storage.storageClassName}
					}} | _
				}
				if parameter.resources != _|_ {resources: *parameter.resources | _}
				_pods
				// Without monitorLabels, every monitor and rule in every namespace, not only those labelled for the release.
				for s in _selectors {
					"\(s)SelectorNilUsesHelmValues": *false | _
					if parameter.monitorLabels != _|_ {"\(s)Selector": *{matchLabels: parameter.monitorLabels} | _}
				}
			}
		}
		alertmanager: {
			enabled: *parameter.alertmanager | _
			podDisruptionBudget: enabled: *parameter.highAvailability | _
			alertmanagerSpec: {
				if parameter.highAvailability {replicas: *2 | _}
				_pods
			}
		}
		grafana: {
			enabled: *parameter.grafana | _
			// Ships the data source and dashboards as labelled ConfigMaps even with the chart's Grafana off, so the
			// grafana addon's sidecars load them.
			forceDeployDatasources: *true | _
			forceDeployDashboards:  *true | _
			// The chart ships the Alertmanager data source whether or not Alertmanager runs.
			sidecar: datasources: alertmanager: enabled: *parameter.alertmanager | _
			_pods
		}
		nodeExporter: enabled: *parameter.nodeExporter | _
		kubeStateMetrics: enabled: *parameter.kubeStateMetrics | _
		"kube-state-metrics": _pods
		kubeEtcd: enabled:              *parameter.controlPlane | _
		kubeScheduler: enabled:         *parameter.controlPlane | _
		kubeControllerManager: enabled: *parameter.controlPlane | _
		kubeProxy: enabled:             *parameter.controlPlane | _
		defaultRules: create:           *parameter.defaultRules | _
	}
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-prometheus"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
