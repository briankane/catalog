package main

import (
	"list"
	"regexp"
	"strconv"
	"strings"
)

// Kyverno's CRDs, as each release publishes them one file apiece, the same 22 from 1.17.0 on.
_crdFiles: [
	"kyverno.io_cleanuppolicies",
	"kyverno.io_clustercleanuppolicies",
	"kyverno.io_clusterpolicies",
	"kyverno.io_globalcontextentries",
	"kyverno.io_policies",
	"kyverno.io_policyexceptions",
	"kyverno.io_updaterequests",
	"policies.kyverno.io_deletingpolicies",
	"policies.kyverno.io_generatingpolicies",
	"policies.kyverno.io_imagevalidatingpolicies",
	"policies.kyverno.io_mutatingpolicies",
	"policies.kyverno.io_namespaceddeletingpolicies",
	"policies.kyverno.io_namespacedgeneratingpolicies",
	"policies.kyverno.io_namespacedimagevalidatingpolicies",
	"policies.kyverno.io_namespacedmutatingpolicies",
	"policies.kyverno.io_namespacedvalidatingpolicies",
	"policies.kyverno.io_policyexceptions",
	"policies.kyverno.io_validatingpolicies",
	"reports.kyverno.io_clusterephemeralreports",
	"reports.kyverno.io_ephemeralreports",
	"wgpolicyk8s.io_clusterpolicyreports",
	"wgpolicyk8s.io_policyreports",
]

// The Kyverno release a chart carries, where it breaks the rule below. Chart 3.N.p carries Kyverno 1.(N+10).p from
// 3.5.0 on.
_appVersions: [string]: string
_appVersions: {}

let Chart = "^3\\.([0-9]+)\\.([0-9]+)$"
_appVersion: [
	if _appVersions[parameter.version] != _|_ {_appVersions[parameter.version]},
	if parameter.version =~ Chart {
		let M = regexp.FindSubmatch(Chart, parameter.version)
		"1.\(strconv.Atoi(M[1])+10).\(M[2])"
	},
	// Anything else is refused by the shared install, naming the version.
	parameter.version,
][0]

_controllers: ["admissionController", "backgroundController", "cleanupController", "reportsController"]

// Namespaces no policy reaches: kube-system, as the chart has it, and excludeNamespaces. Kyverno adds its own.
_excluded: ["kube-system", for n in parameter.excludeNamespaces if n != "kube-system" {n}]

_kyverno: {
	crds: install: *false | _
	global: {
		if parameter.imageRegistry != _|_ {image: registry: *strings.TrimSuffix(parameter.imageRegistry, "/") | _}
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
		if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
	}
	config: {
		webhooks: namespaceSelector: *{matchExpressions: [{key: "kubernetes.io/metadata.name", operator: "NotIn", values: _excluded}]} | _
		resourceFiltersIncludeNamespaces: *parameter.excludeNamespaces | _
		// ResourceTrackers are cluster scoped, so no namespace exclusion reaches them, and a policy refusing one stops
		// every Application, vela-system's addons included.
		if list.Contains(parameter.excludeNamespaces, "vela-system") {resourceFiltersInclude: *["[ResourceTracker,*,*]"] | _}
	}
	features: policyExceptions: {
		enabled: *parameter.policyExceptions | _
		if parameter.policyExceptions {namespace: *parameter.exceptionNamespace | _}
	}
	for c in _controllers {
		"\(c)": {
			replicas: *parameter.replicas | _
			serviceMonitor: enabled: *parameter.monitoring | _
			if parameter.affinity != _|_ {
				// The chart takes each part of a pod's affinity as a value of its own.
				for k in ["nodeAffinity", "podAffinity", "podAntiAffinity"] if parameter.affinity[k] != _|_ {
					"\(k)": *parameter.affinity[k] | _
				}
			}
		}
	}
	if parameter.resources != _|_ {admissionController: container: resources: *parameter.resources | _}
}

_install: {
	// The CRDs the charts install, for the owners check to read by name.
	crdNames: [
		"cleanuppolicies.kyverno.io",
		"clustercleanuppolicies.kyverno.io",
		"clusterephemeralreports.reports.kyverno.io",
		"clusterpolicies.kyverno.io",
		"clusterpolicyreports.wgpolicyk8s.io",
		"clusterreports.openreports.io",
		"deletingpolicies.policies.kyverno.io",
		"ephemeralreports.reports.kyverno.io",
		"generatingpolicies.policies.kyverno.io",
		"globalcontextentries.kyverno.io",
		"imagevalidatingpolicies.policies.kyverno.io",
		"mutatingpolicies.policies.kyverno.io",
		"namespaceddeletingpolicies.policies.kyverno.io",
		"namespacedgeneratingpolicies.policies.kyverno.io",
		"namespacedimagevalidatingpolicies.policies.kyverno.io",
		"namespacedmutatingpolicies.policies.kyverno.io",
		"namespacedvalidatingpolicies.policies.kyverno.io",
		"policies.kyverno.io",
		"policyexceptions.kyverno.io",
		"policyexceptions.policies.kyverno.io",
		"policyreports.wgpolicyk8s.io",
		"reports.openreports.io",
		"updaterequests.kyverno.io",
		"validatingpolicies.policies.kyverno.io",
	]

	name:      "kyverno"
	namespace: parameter.namespace
	chart: {
		source:  "kyverno"
		repoURL: "https://kyverno.github.io/kyverno"
		version: parameter.version
		// The first chart serving policies.kyverno.io/v1, which the definitions write, and the 22 CRD files above.
		minVersion: "3.7.0"
		majors: [3]
	}
	// The CRDs Job applies the CRDs on every installer: the chart's are in its subcharts' templates, under crds.install.
	keepCRDs: true
	crdJob: urls: [for f in _crdFiles {"\(strings.TrimSuffix(parameter.crdsURL, "/"))/v\(_appVersion)/\(f).yaml"}]
	chartsAfter: [_webhookOwner.name]
	// The same list of charts whatever podSecurity is, so values is keyed by chart name either way.
	charts: [
		{name: "kyverno", values: _kyverno},
		if parameter.podSecurity.enabled {
			name: "kyverno-policies"
			after: ["kyverno"]
			values: {
				podSecurityStandard:     *parameter.podSecurity.level | _
				validationFailureAction: *parameter.podSecurity.action | _
				vpolExclude: excludeNamespaces: *parameter.excludeNamespaces | _
			}
		},
	]
}

// Kyverno makes a ClusterRole named *:webhook, labelled app.kubernetes.io/component: kyverno, the owner of its
// resource, policy and verify webhook configurations, so deleting it deletes them. Nothing else does on the vela
// installer, which removes the chart's objects without its pre-delete hooks, and Kyverno can't once its own access has
// gone. Left behind, they refuse every write a policy on Fail covered. The charts wait for it, so that on disable it
// goes last: a Kyverno still running when it goes writes the webhook configurations again, with no owner.
_webhookOwner: {
	name: "kyverno-webhook-owner"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRole"
		metadata: {
			name: "kyverno:webhook"
			labels: "app.kubernetes.io/component": "kyverno"
		}
		rules: []
	}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			if parameter.chartInstall {_webhookOwner},
			for c in _install.components {c},
		]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-kyverno"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
