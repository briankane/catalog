package main

import (
	"list"
	"strconv"
	"strings"
)

_repo: "https://ray-project.github.io/kuberay-helm"

// The version's major and minor, where it has them.
_mm: [if parameter.version =~ "^[0-9]+\\.[0-9]+\\." {[for x in strings.Split(parameter.version, ".")[0:2] {strconv.Atoi(x)}]}, [0, 0]][0]
_minor: "\(_mm[0]).\(_mm[1])"
_from18: _mm[0] > 1 || (_mm[0] == 1 && _mm[1] >= 8)

// Each minor's feature gates: the chart's list, in its order, and the rest the operator knows. The operator refuses a
// gate it doesn't know, so a gate is checked against the minor installed.
_chartGates: {
	"1.7": {
		listed: [
			{name: "RayClusterStatusConditions", enabled: true},
			{name: "RayJobDeletionPolicy", enabled: true},
			{name: "RayMultiHostIndexing", enabled: true},
			{name: "RayServiceIncrementalUpgrade", enabled: true},
			{name: "RayCronJob", enabled: false},
			{name: "RayClusterMTLS", enabled: false},
			{name: "RayClusterNetworkPolicy", enabled: false},
			{name: "RayClusterHistoryServer", enabled: false},
		]
		others: ["SidecarSubmitterRestart", "GCSFaultToleranceEmbeddedStorage", "KubernetesWAS"]
	}
	"1.8": {
		listed: [
			for g in _chartGates["1.7"].listed {g},
			{name: "RayNodeEventForwarder", enabled: false},
			{name: "NodeLabelDelivery", enabled: false},
		]
		others: [for g in _chartGates["1.7"].others {g}, "GCSFaultToleranceActivePassiveHead"]
	}
}
// A minor the addon doesn't list takes 1.8's gates, while the version is refused.
_gates: [if _chartGates[_minor] != _|_ {_chartGates[_minor]}, _chartGates["1.8"]][0]
_known: [for g in _gates.listed {g.name}, for g in _gates.others {g}]
_listed: [for g in _gates.listed {g.name}]
_setGates: *parameter.featureGates | {}

// The hub's Kubernetes minor as of the last enable, upgrade or parameter change, or -1 where it isn't known.
_kube: [
	if context.cluster != _|_ if context.cluster.kubernetesVersion != _|_ {context.cluster.kubernetesVersion.minor},
	-1,
][0]

_problems: [
	for n, _ in _setGates if !list.Contains(_known, n) {"featureGates: KubeRay \(_minor) has no gate \(n): it knows \(strings.Join(_known, ", "))"},
	if _setGates.KubernetesWAS != _|_ if _setGates.KubernetesWAS if _kube >= 0 if _kube < 37 {
		"featureGates: KubernetesWAS gang-schedules through scheduling.k8s.io/v1alpha3, which needs Kubernetes 1.37 or later, and this cluster runs 1.\(_kube)"
	},
	if parameter.webhooks if !_from18 {"webhooks need KubeRay 1.8.0 or later, and version is \(parameter.version)"},
	if parameter.webhooks if parameter.watchNamespaces != _|_ {
		"webhooks can't go with watchNamespaces: the webhook configurations are cluster-wide, and the operator then holds Roles in those namespaces alone"
	},
]
// Addon templates take no errs, so a refusal is a conflict whose path is the message.
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

let Registry = [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]
let CRDs = strings.TrimSuffix(parameter.crdsURL, "/")
_crdPlurals: ["rayclusters", "raycronjobs", "rayjobs", "rayservices"]

_install: {
	// The CRDs the CRDs Job applies, for the owners check to read by name.
	crdNames: ["rayclusters.ray.io", "rayjobs.ray.io", "rayservices.ray.io", "raycronjobs.ray.io"]

	name:      "kuberay-operator"
	namespace: parameter.namespace
	chart: {
		source:  "kuberay-operator"
		repoURL: _repo
		version: parameter.version
		// The oldest line with patches, and whose CRDs carry the fields the definitions write.
		minVersion: "1.7.0"
		majors: [1]
	}
	// Nothing to keep: the chart's crds/ never install, and KubeVela never tracks what the CRDs Job applies.
	keepCRDs: false
	// The chart's crds/ never install: the CRDs Job applies the release's own, server-side, as they pass the 256 KiB a
	// client-side apply can hold, on every installer and upgrade. Nothing uninstalls them.
	crdJob: urls: [for p in _crdPlurals {"\(CRDs)/v\(parameter.version)/ray-operator/config/crd/bases/ray.io_\(p).yaml"}]

	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		replicas: *parameter.replicas | _
		image: {
			tag: *"v\(parameter.version)" | _
			if Registry != "" {repository: *"\(Registry)/kuberay/operator" | _}
		}
		rbacEnable: *true | _
		// KubeRay sets up its scheduler as it starts: a change of choice restarts the operator.
		annotations: "kuberay.addons.oam.dev/batch-scheduler": *parameter.batchScheduler | _
		if parameter.batchScheduler != "none" {batchScheduler: name: *parameter.batchScheduler | _}
		webhooks: enabled: *parameter.webhooks | _
		metrics: serviceMonitor: enabled: *parameter.monitoring | _
		if parameter.featureGates != _|_ {
			featureGates: *[
				for g in _gates.listed {name: g.name, enabled: *_setGates[g.name] | g.enabled},
				for n in list.SortStrings([for k, _ in _setGates {k}]) if !list.Contains(_listed, n) {name: n, enabled: _setGates[n]},
			] | _
		}
		if parameter.watchNamespaces != _|_ {
			singleNamespaceInstall: *true | _
			watchNamespace:         *parameter.watchNamespaces | _
		}
		if parameter.resources != _|_ {resources: *parameter.resources | _}
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
		if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
		if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
	}

	// A check that no other KubeRay operator runs where this one goes, then the deploy: the CRDs Job applies
	// server-side, so nothing else would notice one already there. The tree rules go to the hub alone.
	topologies: ["deploy-kuberay"]
	deploySteps: [
		if parameter.chartInstall {
			name: "kuberay-existing"
			type: "kuberay-check"
			properties: {policies: ["deploy-kuberay"], namespace: parameter.namespace, release: _release}
		},
		if len(_chartNames) > 0 {
			name: "deploy"
			type: "deploy"
			properties: policies: ["deploy-kuberay", "kuberay-chart"]
		},
		{
			name: "deploy-hub"
			type: "deploy"
			properties: policies: ["deploy-kuberay-hub", "kuberay-hub"]
		},
	]
}

_release: [if parameter.releaseName != _|_ {parameter.releaseName}, "kuberay-operator"][0]

// The vela installer's release is healthy once the operator is available. The chart names it kuberay-operator
// whatever the release.
_chartComponents: [for c in _install.components {
	c
	if c.type == "helmchart" {properties: healthStatus: [{resource: {kind: "Deployment", name: "kuberay-operator"}, condition: type: "Available"}]}
}]
_chartNames: [for c in _chartComponents {c.name}]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _chartComponents {c}, _topology]
		policies: [
			for p in _install.policies {p},
			{
				type: "topology"
				name: "deploy-kuberay"
				properties: {
					if parameter.clusters != _|_ if len(parameter.clusters) > 0 {clusters: parameter.clusters}
					if parameter.clusters == _|_ || len(*parameter.clusters | []) == 0 {clusterLabelSelector: {}}
				}
			},
			{
				// VelaUX reads the resource tree rules on the hub, wherever KubeRay runs.
				type: "topology"
				name: "deploy-kuberay-hub"
				properties: clusters: ["local"]
			},
			if len(_chartNames) > 0 {
				type: "override"
				name: "kuberay-chart"
				properties: selector: _chartNames
			},
			{
				type: "override"
				name: "kuberay-hub"
				properties: selector: [_topology.name]
			},
		]
		// The shared install's steps around these deploy steps; with no chart, the hub's alone.
		workflow: steps: _install.steps
	}
}
