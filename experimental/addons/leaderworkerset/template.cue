package main

import (
	"strings"
)

// LeaderWorkerSet's controller and webhooks from its chart, with the CRDs from the same release applied by a Job,
// since the chart keeps them in crds/ (2.9 MiB, which Helm never upgrades and which passes the 1 MiB release Secret).
// The groups themselves are the crate's leader-worker-set component, in Applications of their own.
//
//   guard ◄ CRDs Job ◄ lws ◄ verify (controller ready, CRDs established, webhooks carrying a CA)

_topology: "deploy-leaderworkerset"

// The chart's namespace. Every CRD's conversion webhook names lws-webhook-service in lws-system, so the controller
// runs there.
_namespace: "lws-system"

// The release, and so the controller's name: the chart names its objects after a release that holds "lws".
_release: "lws"

_version: strings.TrimPrefix(parameter.version, "v")

// The minors this addon knows: each ships the same three CRDs in charts/lws/crds/ at its tag.
_minors: ["1.0", "1.1"]
_mm: [if _version =~ "^[0-9]+\\.[0-9]+\\." {strings.Join(strings.Split(_version, ".")[0:2], ".")}, ""][0]
_known: len([for m in _minors if m == _mm {m}]) > 0
_crdFiles: [
	"disaggregatedset.x-k8s.io_disaggregatedsetrolescalers.yaml",
	"disaggregatedset.x-k8s.io_disaggregatedsets.yaml",
	"leaderworkerset.x-k8s.io_leaderworkersets.yaml",
]

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
_problems: [
	if parameter.chartInstall if strings.HasPrefix(_mm, "1.") if !_known {
		"leaderworkerset \(parameter.version) is not a release this addon knows (1.0, 1.1): it applies the CRDs and sets the chart values of those alone. A later minor comes with a later addon"
	},
	if parameter.highAvailability if parameter.replicas < 2 {
		"highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one pod blocks every drain"
	},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]
_gates: [if parameter.featureGates != _|_ {parameter.featureGates}, {}][0]

_install: {
	crdNames: [
		"disaggregatedsetrolescalers.disaggregatedset.x-k8s.io",
		"disaggregatedsets.disaggregatedset.x-k8s.io",
		"leaderworkersets.leaderworkerset.x-k8s.io",
	]
	name:      _release
	namespace: _namespace
	chart: {
		source:  "lws"
		repoURL: "oci://registry.k8s.io/lws/charts"
		// The registry tags each chart with a v, as its Chart.yaml does.
		version: "v\(_version)"
		// 1.0 is the first release that ships DisaggregatedSet, which llm-d's prefill and decode pools need.
		minVersion: "v1.0.0"
		majors: [1]
	}
	crdJob: urls: [for f in _crdFiles {"\(strings.TrimSuffix(parameter.crdsURL, "/"))/v\(_version)/charts/lws/crds/\(f)"}]
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		replicaCount: *parameter.replicas | _
		pdb: enabled:      *parameter.highAvailability | _
		enablePrometheus:  *parameter.monitoring | _
		enableCertManager: *parameter.certManager | _
		if _mm == "1.0" {
			// 1.0 installs the DisaggregatedSet webhook and roles only when asked; 1.1 always does.
			enableDisaggregatedSet: *true | _
		}
		if _mm != "1.0" {
			metadataProtection: enabled: *parameter.metadataProtection | _
		}
		if len(_gates) > 0 {
			featureGates: *_gates | _
		}
		if _gates.AutoComputeDomain != _|_ if _gates.AutoComputeDomain {
			computeDomainManagement: enabled: *true | _
		}
		if parameter.gangScheduler != "none" {
			gangSchedulingManagement: schedulerProvider: *parameter.gangScheduler | _
		}
		if parameter.resources != _|_ {resources: *parameter.resources | _}
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
		if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
		if _registry != "" {
			image: manager: repository: *"\(_registry)/lws/lws" | _
		}
	}
	topologies: [_topology]
	// The guard first; then the CRDs Job and the chart, in one step.
	if !_migrate.run {
		deploySteps: [for s in _migrate.guardSteps {s}, {
			name: "deploy"
			type: "deploy"
			properties: policies: [_topology]
		}]
	}
	// The verify Job then waits for the controller and its webhooks.
	ready: after: [for s in _migrate.verifySteps {s}]
}

_migrate: {
	topology: _topology
	// No earlier version of this addon exists, so no upgrade migrates anything.
	from: major: 0
	access: []
	// existing-install lists Deployments in every namespace, for a LeaderWorkerSet controller under any name.
	guard: {
		access: [{apiGroups: ["apps"], resources: ["deployments"], verbs: ["list"]}]
		context: {controllerNamespace: _namespace, release: _release}
	}
	// lws-ready reads the controller, the CRDs and the webhook configurations, by name.
	verify: {
		let Webhooks = [
			{kind: "MutatingWebhookConfiguration", name: "lws-mutating-webhook-configuration"},
			{kind: "ValidatingWebhookConfiguration", name: "lws-validating-webhook-configuration"},
		]
		access: [
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["\(_release)-controller-manager"], verbs: ["get"]},
			{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: _install.crdNames, verbs: ["get"]},
			{apiGroups: ["admissionregistration.k8s.io"], resources: ["mutatingwebhookconfigurations"], resourceNames: ["lws-mutating-webhook-configuration"], verbs: ["get"]},
			{apiGroups: ["admissionregistration.k8s.io"], resources: ["validatingwebhookconfigurations"], resourceNames: ["lws-validating-webhook-configuration"], verbs: ["get"]},
		]
		context: {
			controllerNamespace: _namespace
			controllerName:      "\(_release)-controller-manager"
			crds:                _install.crdNames
			webhooks:            Webhooks
		}
	}
	deploy: [for c in _install.components {c.name}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _install.components {c},
			for c in _migrate.components {c},
		]
		policies: [
			for p in _install.policies {p},
			for p in _migrate.policies {p},
			{
				type: "topology"
				name: _topology
				properties: {
					if parameter.clusters != _|_ {clusters: parameter.clusters}
					if parameter.clusters == _|_ {clusters: ["local"]}
				}
			},
		]
	}
}
