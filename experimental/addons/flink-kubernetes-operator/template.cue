package main

import (
	"regexp"
	"strconv"
	"strings"
)

// The version's minor, for the CRDs it ships. A version the shared install refuses reads as the newest.
_minor: [if parameter.version =~ "^1\\.[0-9]+\\.[0-9]+$" {strconv.Atoi(regexp.FindSubmatch("^1\\.([0-9]+)\\.", parameter.version)[1])}, 16][0]

// The operator's CRDs at a release: FlinkBlueGreenDeployment from 1.14.
_crdFiles: [
	if _minor >= 14 {"flinkbluegreendeployments"},
	"flinkdeployments",
	"flinksessionjobs",
	"flinkstatesnapshots",
]

// Apache publishes each release's chart in a repository of its own. archive.apache.org keeps every release, where
// downloads.apache.org drops one a few months on.
_chartRepo: "https://archive.apache.org/dist/flink/flink-kubernetes-operator-\(parameter.version)/"

// The image: a mirror by imageRegistry, or 1.4.0's imageRepository when it names one, at the version's tag.
_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]
_repository: [
	if _registry != "" {"\(_registry)/apache/flink-kubernetes-operator"},
	if parameter.imageRepository != _|_ if parameter.imageRepository != "apache/flink-kubernetes-operator" {parameter.imageRepository},
	"",
][0]

// The operator's configuration, as the chart writes it, and the lines the parameters add.
_chartConfig: [
	"kubernetes.operator.metrics.reporter.slf4j.factory.class: org.apache.flink.metrics.slf4j.Slf4jReporterFactory",
	"kubernetes.operator.metrics.reporter.slf4j.interval: 5 MINUTE",
	"kubernetes.operator.reconcile.interval: 15 s",
	"kubernetes.operator.observer.progress-check.interval: 5 s",
]
_metricsPort: 9999
_config: [
	if parameter.replicas > 1 {"kubernetes.operator.leader-election.enabled: true"},
	if parameter.replicas > 1 {"kubernetes.operator.leader-election.lease-name: flink-operator-lease"},
	if parameter.monitoring {"kubernetes.operator.metrics.reporter.prom.factory.class: org.apache.flink.metrics.prometheus.PrometheusReporterFactory"},
	if parameter.monitoring {"kubernetes.operator.metrics.reporter.prom.port: \(_metricsPort)"},
]

_operatorPod: {
	if parameter.resources != _|_ {resources: *parameter.resources | _}
	if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
	if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
	if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
	if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
}

_install: {
	// The CRDs the chart installs, for the owners check to read by name.
	crdNames: [for f in _crdFiles {"\(f).flink.apache.org"}]

	// Short, as the migrations' Jobs are named addon-flink-kubernetes-operator-<name>-migrate-<phase>-<hash>, and a Job's
	// name takes 63 characters at most.
	name:      "flink"
	namespace: parameter.namespace
	chart: {
		source:  "flink-kubernetes-operator"
		repoURL: _chartRepo
		version: parameter.version
		// The oldest release still on downloads.apache.org, whose CRDs and values the addon was checked against.
		minVersion: "1.13.0"
		majors: [1]
	}
	// The chart's crds/ never install: the CRDs Job applies them on every installer.
	crdJob: urls: [for f in _crdFiles {"\(strings.TrimSuffix(parameter.crdsURL, "/"))/release-\(parameter.version)/helm/flink-kubernetes-operator/crds/\(f).flink.apache.org-v1.yml"}]
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		image: {
			// Both registries tag each release by its version, so a mirror needs no commit tags.
			tag: *parameter.version | _
			if _repository != "" {repository: *_repository | _}
		}
		webhook: create: *parameter.createWebhook | _
		// 1.4.0's account, so a takeover keeps it and its binding.
		operatorServiceAccount: name: *"flink-kubernetes-operator" | _
		jobServiceAccount: create: *parameter.createJobServiceAccount | _
		rbac: {
			jobRole: create:        *parameter.createJobServiceAccount | _
			jobRoleBinding: create: *parameter.createJobServiceAccount | _
		}
		if parameter.watchNamespaces != _|_ {watchNamespaces: *parameter.watchNamespaces | _}
		replicas: *parameter.replicas | _
		// The leader holds the lease while the new pods start.
		if parameter.replicas > 1 {strategy: type: *"RollingUpdate" | _}
		if len(_config) > 0 {
			// config.yaml wins over the chart's flink-conf.yaml, so it carries the chart's own lines too.
			defaultConfiguration: "config.yaml": *strings.Join([for l in _chartConfig {l}, for l in _config {l}], "\n") | _
		}
		if parameter.monitoring {metrics: port: *_metricsPort | _}
		if len(_operatorPod) > 0 {operatorPod: _operatorPod}
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
	}

	// The tree rules go to the hub alone, so the deploy step the shared install writes is replaced with one for the
	// chart's clusters. An upgrade that runs migrations writes its own, applying _migrate.deploy.
	topologies: ["deploy-flink-kubernetes-operator"]
	if !_migrate.run {
		deploySteps: [{
			name: "deploy"
			type: "deploy"
			properties: policies: ["deploy-flink-kubernetes-operator", "flink-chart"]
		}]
	}
	ready: after: [_hubStep]
}

_hubStep: {
	name: "deploy-hub"
	type: "deploy"
	properties: policies: ["deploy-hub", "flink-relation"]
}

// The operator's metrics, for the prometheus addon, which picks up every PodMonitor.
_podMonitor: {
	name: "flink-pod-monitor"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "monitoring.coreos.com/v1"
		kind:       "PodMonitor"
		metadata: {name: "flink-kubernetes-operator", namespace: parameter.namespace}
		spec: {
			selector: matchLabels: "app.kubernetes.io/name": "flink-kubernetes-operator"
			podMetricsEndpoints: [{port: "metrics"}]
		}
	}]
}

// VelaUX's resource tree: what the operator makes for a FlinkDeployment. Deployment to Pod is built in, and the
// TaskManager pods of a native cluster belong to its JobManager Deployment.
_relation: {
	name: "flink-relation"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name:      "flink-relation"
			namespace: "vela-system"
			labels: {
				"rules.oam.dev/resources":       "true"
				"rules.oam.dev/resource-format": "yaml"
			}
		}
		data: rules: """
			- parentResourceType:
			    group: flink.apache.org
			    kind: FlinkDeployment
			  childrenResourceType:
			    - apiVersion: apps/v1
			      kind: Deployment
			    - apiVersion: v1
			      kind: Service
			    - apiVersion: v1
			      kind: ConfigMap
			    - apiVersion: networking.k8s.io/v1
			      kind: Ingress
			"""
	}]
}

_chartComponents: [
	for c in _install.components {c},
	if parameter.chartInstall if parameter.monitoring {_podMonitor},
]

_migrate: {
	topology: "deploy-flink-kubernetes-operator"
	// The migrations are for an upgrade from 1.4.0, which installed the chart through the fluxcd addon.
	from: major: 1
	takeover: {
		version:     "addon 1.4.0"
		helmRelease: "\(parameter.namespace)/flink-operator-helm"
		release:     "\(parameter.namespace)-flink-operator-helm"
	}
	deploy: [for c in _chartComponents {c.name}]
	// 1.4.0's HelmRelease, in the namespace it installed into.
	access: [{
		apiGroups: ["helm.toolkit.fluxcd.io"]
		resources: ["helmreleases"]
		resourceNames: ["flink-operator-helm"]
		verbs: ["get", "patch"]
	}]
}

// 1.4.0 kept its HelmRelease in the namespace parameter, so a takeover reads it there: another namespace would find
// nothing to take over, and the chart would clash with the operator 1.4.0 still runs.
_previousNamespace: [
	if context.addon.previousParameters != _|_ if context.addon.previousParameters.namespace != _|_ {context.addon.previousParameters.namespace},
	"flink-operator",
][0]
if _migrate.fromEarlier if parameter.chartInstall if _previousNamespace != parameter.namespace {
	_refuseNamespace: "upgrading from flink-kubernetes-operator 1.4.0, which runs the operator in \(_previousNamespace): keep namespace=\(_previousNamespace) for the upgrade, and move it afterwards by disabling and enabling the addon": true & false
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _chartComponents {c}, _relation, for c in _migrate.components {c}]
		if _migrate.run {
			workflow: steps: _migrate.steps
		}
		if !parameter.chartInstall {
			workflow: steps: [_hubStep]
		}
		policies: [for p in _install.policies {p}, for p in _migrate.policies {p}, {
			type: "topology"
			name: "deploy-flink-kubernetes-operator"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}, {
			type: "topology"
			name: "deploy-hub"
			properties: clusters: ["local"]
		}, if parameter.chartInstall {
			type: "override"
			name: "flink-chart"
			properties: selector: [for c in _chartComponents {c.name}, for c in _migrate.components {c.name}]
		}, {
			type: "override"
			name: "flink-relation"
			properties: selector: [_relation.name]
		}, if _migrate.fromEarlier {
			// 1.4.0's flink-operator-ns component owns the namespace the operator runs in. Orphan, not strategy never:
			// a strategy is fixed when a resource is dispatched, so only propagation is read at deletion.
			type: "garbage-collect"
			name: "flink-keep-1x"
			properties: rules: [{
				selector: componentNames: ["flink-operator-ns"]
				propagation: "orphan"
			}]
		}]
	}
}
