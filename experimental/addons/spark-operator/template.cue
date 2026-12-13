package main

import (
	"list"
	"strings"
)

let Registry = [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]
let CRDs = strings.TrimSuffix(parameter.crdsURL, "/")
_release: [if parameter.releaseName != _|_ {parameter.releaseName}, "spark-operator"][0]

// Every namespace is a list holding "", which the chart reads as watch all; labels alone are an empty list beside the
// selector.
_jobNamespaces: [
	if parameter.jobNamespaces != _|_ {parameter.jobNamespaces},
	if parameter.jobNamespaceLabels != _|_ {[]},
	[""],
][0]

// What the controller and the webhook take alike.
#Pods: {
	...
	replicas: *parameter.replicas | _
	podDisruptionBudget: enable: *parameter.highAvailability | _
	if parameter.resources != _|_ {resources: *parameter.resources | _}
	if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
	if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
	if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
	if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
}

_problems: [
	if parameter.jobNamespaces != _|_ if len(parameter.jobNamespaces) == 0 if parameter.jobNamespaceLabels == _|_ {
		"jobNamespaces is empty, which would serve no namespace: leave it unset for every namespace, or name some"
	},
	if parameter.featureGates != _|_ if parameter.featureGates.DefaultTimeToLive != _|_ if parameter.featureGates.DefaultTimeToLive {
		"featureGates DefaultTimeToLive deletes finished SparkApplications, which KubeVela applies again and so runs again: leave it off, and clean runs up with an apply-once policy instead"
	},
	if parameter.highAvailability if parameter.replicas < 2 {
		"highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one pod blocks every node drain"
	},
]
// Addon templates take no errs, so a refusal is a conflict whose path is the message.
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

_install: {
	// The CRDs the Job applies, for the owners check to read by name.
	crdNames: [for p in _crdPlurals {"\(p).sparkoperator.k8s.io"}]

	name:      "spark-operator"
	namespace: parameter.namespace
	chart: {
		source:  "spark-operator"
		repoURL: "https://kubeflow.github.io/spark-operator"
		version: parameter.version
		// The first chart past GHSA-3wmx-6347-72vv (fixed in 2.5.2) to take jobNamespaceSelector as an object, the one
		// shape of values the addon writes.
		minVersion: "2.6.0"
		majors: [2]
		// The webhook writes its own CA into both webhook configurations, which Argo CD would otherwise put back on
		// each sync.
		ignoreDifferences: [for k in ["MutatingWebhookConfiguration", "ValidatingWebhookConfiguration"] {
			group: "admissionregistration.k8s.io"
			kind:  k
			jqPathExpressions: [".webhooks[]?.clientConfig.caBundle"]
		}]
	}
	// The chart's three CRDs are in crds/, which Helm never upgrades, and two pass 256 KiB: the Job applies the
	// release's own, server-side, on every installer. Nothing uninstalls them.
	crdJob: urls: [for p in _crdPlurals {"\(CRDs)/v\(parameter.version)/config/crd/bases/sparkoperator.k8s.io_\(p).yaml"}]

	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		hook: upgradeCrd: *false | _
		if Registry != "" || parameter.imagePullSecrets != _|_ {
			image: {
				if Registry != "" {registry: *Registry | _}
				if parameter.imagePullSecrets != _|_ {pullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
			}
		}
		controller: #Pods & {
			if parameter.workers != _|_ {workers: *parameter.workers | _}
			if parameter.featureGates != _|_ {
				featureGates: *[for k in list.SortStrings([for g, _ in parameter.featureGates {g}]) {name: k, enabled: parameter.featureGates[k]}] | _
			}
			batchScheduler: {
				enable: *(parameter.gangScheduling == "volcano") | _
				if parameter.gangScheduling == "volcano" {default: *"volcano" | _}
			}
		}
		// The webhook sets volumes, tolerations and affinity on the driver and executor pods: 2.x relies on it.
		webhook: #Pods & {enable: *true | _}
		spark: {
			jobNamespaces: *_jobNamespaces | _
			if parameter.jobNamespaceLabels != _|_ {jobNamespaceSelector: matchLabels: *parameter.jobNamespaceLabels | _}

			// A driver's account and Role are the spark/v1alpha1/service-account component's, per namespace.
			serviceAccount: create: *false | _
			rbac: create:           *false | _
		}
		prometheus: podMonitor: create: *parameter.monitoring | _
		certManager: enable: *parameter.certManager | _
	}

	// A check that no other Spark operator runs where this one goes, then the deploy: the CRDs Job applies
	// server-side, so nothing else would notice one already there. The tree rules go to the hub alone.
	topologies: ["deploy-spark-operator"]
	deploySteps: [
		if parameter.chartInstall {
			name: "spark-operator-existing"
			type: "spark-operator-check"
			properties: {policies: ["deploy-spark-operator"], namespace: parameter.namespace, release: _release}
		},
		if len(_chartNames) > 0 {
			name: "deploy"
			type: "deploy"
			properties: policies: ["deploy-spark-operator", "spark-operator-chart"]
		},
		{
			name: "deploy-hub"
			type: "deploy"
			properties: policies: ["deploy-spark-operator-hub", "spark-operator-hub"]
		},
	]
}

_crdPlurals: ["sparkapplications", "scheduledsparkapplications", "sparkconnects"]

// The vela installer's release is healthy once the controller and the webhook are available.
let Fullname = [if strings.Contains(_release, "spark-operator") {_release}, "\(_release)-spark-operator"][0]
_health: [
	{resource: {kind: "Deployment", name: "\(Fullname)-controller"}, condition: type: "Available"},
	{resource: {kind: "Deployment", name: "\(Fullname)-webhook"}, condition: type: "Available"},
]

_chartComponents: [for c in _install.components {
	c
	if c.type == "helmchart" {properties: healthStatus: _health}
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
				name: "deploy-spark-operator"
				properties: {
					if parameter.clusters != _|_ if len(parameter.clusters) > 0 {clusters: parameter.clusters}
					if parameter.clusters == _|_ || len(*parameter.clusters | []) == 0 {clusterLabelSelector: {}}
				}
			},
			{
				// VelaUX reads the resource tree rules on the hub, wherever the operator runs.
				type: "topology"
				name: "deploy-spark-operator-hub"
				properties: clusters: ["local"]
			},
			if len(_chartNames) > 0 {
				type: "override"
				name: "spark-operator-chart"
				properties: selector: _chartNames
			},
			{
				type: "override"
				name: "spark-operator-hub"
				properties: selector: [_topology.name]
			},
		]
		// The shared install's steps around these deploy steps; with no chart, the hub's alone.
		workflow: steps: _install.steps
	}
}
