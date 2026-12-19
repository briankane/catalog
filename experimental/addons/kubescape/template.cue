package main

import (
	"strings"
)

// The Kubescape operator as its chart lays it out, released in kubescape: the operator, the posture scanner, kubevuln,
// the results storage behind an aggregated APIService, and the node agent on every node. The chart's crds/ come from
// the CRDs Job, so they upgrade with the chart; its templates/ CRDs upgrade with Helm.
//
//   guard ◄ kubescape-namespace ◄ CRDs Job ◄ kubescape ◄ kubescape-results-view, kubescape-in-use-guard ◄ kubescape-in-use
//                                                ▲ verify (the storage APIService available)
//
// Disabling deletes kubescape-in-use first, which an admission policy refuses while a ClusterSecurityException exists. Helm then removes the APIService ahead of the storage that serves it.

_topology: "deploy-kubescape"
_namespace: "kubescape"
_apiService: "v1beta1.spdx.softwarecomposition.kubescape.io"

_clusters: [if parameter.clusters != _|_ if len(parameter.clusters) > 0 {parameter.clusters}, ["local"]][0]
_multi: len(_clusters) > 1
_clusterName: [if parameter.clusterName != _|_ {parameter.clusterName}, _clusters[0]][0]
_minor: [for m in [strings.Split(parameter.version, ".")] if len(m) == 3 {"\(m[0]).\(m[1])"}, ""][0]

// The CRDs in the chart's crds/, and its alert subchart's, as each minor ships them: the CRDs Job applies these, and
// the chart installs without them.
_crdFilesFor: {
	let Same = [
		"charts/kubescape-operator/crds/cluster-security-exception.crd.yaml",
		"charts/kubescape-operator/crds/operator-command.crd.yaml",
		"charts/kubescape-operator/crds/rules.crd.yaml",
		"charts/kubescape-operator/crds/security-exception.crd.yaml",
		"charts/kubescape-operator/crds/service-scan-result.crd.yaml",
		"charts/dependency_chart/clustered-crds/crds/runtime-rule-binding.crd.yaml",
	]
	"1.40": Same
	"1.41": Same
	"1.42": Same
	"1.43": Same
}

_backend: parameter.backend != _|_
_cloudSecret: [if _backend {parameter.backend.secret}, ""][0]

// What a user may not set through values: each lands in the Application and the ResourceTracker as written (a backend
// key, a registry password), or turns on what the addon keeps off (an upgrader that fights it, remediation that changes
// workloads behind KubeVela's back, CA keys rendered into Secrets).
let V = [if parameter.values != _|_ {parameter.values}, {}][0]
let Caps = [if V.capabilities != _|_ {V.capabilities}, {}][0]
_valueProblems: [
	for k in ["server", "account", "accessKey"] if V[k] != _|_ if V[k] != null if V[k] != "" {
		[
			if k == "server" {"values.server would turn on sending results to a backend: set backend.server, with its credentials in a kubescape-backend Config"},
			"values.\(k) would put the backend's credentials in the Application: make a kubescape-backend Config and set backend",
		][0]
	},
	if V.credentials != _|_ if V.credentials.cloudSecret != _|_ if V.credentials.cloudSecret != null if V.credentials.cloudSecret != "" {
		"values.credentials.cloudSecret is the addon's to set: name the Secret in backend.secret"
	},
	if V.imagePullSecret != _|_ if V.imagePullSecret.password != _|_ if V.imagePullSecret.password != "" {
		"values.imagePullSecret.password would put a registry password in the Application: make the pull Secret in kubescape and name it in imagePullSecrets"
	},
	if V.imageScanning != _|_ if V.imageScanning.privateRegistries != _|_ if V.imageScanning.privateRegistries.credentials != _|_
	for c in V.imageScanning.privateRegistries.credentials if c.password != _|_ if c.password != "" {
		"values.imageScanning.privateRegistries.credentials would put a registry password in the Application: turn on registryCredentials, and the scanner reads the cluster's pull Secrets"
	},
	if V.certificates != _|_ if V.certificates.strategy != _|_ if V.certificates.strategy != "initContainer" {
		"values.certificates.strategy \(V.certificates.strategy) would render the storage and webhook CA keys into Secrets the ResourceTracker records: the addon makes them at run time, in init containers"
	},
	for k in ["autoUpgrading", "remediation", "manageWorkloads"] if Caps[k] != _|_ if Caps[k] == "enable" {
		[
			if k == "autoUpgrading" {"values.capabilities.autoUpgrading would run Kubescape's own Helm upgrader, which fights the addon over the release: change version instead"},
			"values.capabilities.\(k) would give the operator write access to workloads, to change them behind KubeVela's back"
		][0]
	},
]

_problems: [
	if parameter.chartInstall if _crdFilesFor[_minor] == _|_ {
		"version \(parameter.version) is not a kubescape-operator release this addon knows the CRDs of: 1.40 to 1.43. A later minor comes with a later addon"
	},
	if parameter.scanners.runtimeDetection if !parameter.scanners.runtimeObservability {
		"scanners.runtimeDetection alerts on behaviour outside what the node agent learned, and needs scanners.runtimeObservability on"
	},
	if parameter.includeNamespaces != _|_ if len(parameter.includeNamespaces) > 0 if parameter.excludeNamespaces != _|_ if len([for n in parameter.includeNamespaces for x in parameter.excludeNamespaces if n == x {n}]) > 0 {
		"includeNamespaces and excludeNamespaces both name \(strings.Join([for n in parameter.includeNamespaces for x in parameter.excludeNamespaces if n == x {n}], ", ")): name each namespace in one"
	},
	if _multi if parameter.installWith != "vela" {
		"clusters names \(len(_clusters)) clusters, each scanned under its own name, which only installWith vela can set per cluster: install with vela, or enable the addon once per cluster"
	},
	if _multi if parameter.clusterName != _|_ {
		"clusterName names one cluster, and clusters names \(len(_clusters)): leave clusterName out, and each cluster is scanned under its own name"
	},
	if _multi if parameter.migration.attach != _|_ {
		"migration.attach runs one deploy for every cluster, and clusters names \(len(_clusters)), each scanned under its own name: attach migrations with one cluster at a time"
	},
	for p in _valueProblems {p},
]

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
_refuse: {if len(_problems) > 0 {"\(_problems[0])": true & false}}

let S = parameter.scanners
let Cap = {
	#on: bool
	out: [if #on {"enable"}, "disable"][0]
}
let Pods = {
	if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
	if parameter.affinity != _|_ {affinity: parameter.affinity}
	if parameter.priorityClassName != _|_ {priorityClassName: parameter.priorityClassName}
}
// Each component's own nodeSelector wins over customScheduling's, and the chart sets one on each.
let NodeSelector = {
	"kubernetes.io/os": "linux"
	if parameter.nodeSelector != _|_ {parameter.nodeSelector}
}

_kubescape: {
	chartDefaults: "\(parameter.version)": *true | _
	clusterName: *_clusterName | _
	defaultFrameworks: *parameter.frameworks | _
	excludeControls: *parameter.excludeControls | _
	if parameter.includeNamespaces != _|_ {includeNamespaces: *strings.Join(parameter.includeNamespaces, ",") | _}
	excludeNamespaces: *strings.Join(parameter.excludeNamespaces, ",") | _
	// Made at run time in init containers, never rendered, and kept from one pod to the next in the Secret they make.
	certificates: strategy: "initContainer"
	if _backend {
		server: *parameter.backend.server | _
		credentials: cloudSecret: _cloudSecret
	}
	capabilities: {
		configurationScan:    *(Cap & {#on: S.posture}).out | _
		vulnerabilityScan:    *(Cap & {#on: S.vulnerabilities}).out | _
		nodeScan:             *(Cap & {#on: S.nodes}).out | _
		relevancy:            *(Cap & {#on: S.relevancy}).out | _
		runtimeObservability: *(Cap & {#on: S.runtimeObservability}).out | _
		networkPolicyService: *(Cap & {#on: S.networkPolicies}).out | _
		runtimeDetection:     *(Cap & {#on: S.runtimeDetection}).out | _
		malwareDetection:     *(Cap & {#on: S.malware}).out | _
		continuousScan:       *(Cap & {#on: S.continuous}).out | _
		riskAcceptance:       *(Cap & {#on: parameter.exceptions}).out | _
		prometheusExporter:   *(Cap & {#on: parameter.monitoring}).out | _
		// Each changes the cluster or the release behind KubeVela's back, or reaches a backend for more than results.
		autoUpgrading:       "disable"
		remediation:         "disable"
		manageWorkloads:     "disable"
		sandboxGateway:      "disable"
		sandboxPolicy:       "disable"
		sandboxSeccomp:      "disable"
		agentRuntimePosture: "disable"
		syncSBOM:            "disable"
		sbomExport:          "disable"
	}
	global: enableClusterWideSecretAccess: *parameter.registryCredentials | _
	kubescape: {
		skipUpdateCheck:   *!parameter.offline.updateCheck | _
		downloadArtifacts: *parameter.offline.downloadFrameworks | _
		nodeSelector:      *NodeSelector | _
		if parameter.resources.kubescape != _|_ {resources: *parameter.resources.kubescape | _}
		if parameter.monitoring {serviceMonitor: enabled: *true | _}
	}
	operator: {
		if !parameter.offline.updateCheck {env: *[{name: "KS_SKIP_UPDATE_CHECK", value: "true"}] | _}
		nodeSelector: *NodeSelector | _
		if parameter.resources.operator != _|_ {resources: *parameter.resources.operator | _}
	}
	kubevuln: {
		nodeSelector: *NodeSelector | _
		if parameter.resources.kubevuln != _|_ {resources: *parameter.resources.kubevuln | _}
	}
	storage: {
		nodeSelector: *NodeSelector | _
		if parameter.resources.storage != _|_ {resources: *parameter.resources.storage | _}
	}
	nodeAgent: {
		if parameter.resources.nodeAgent != _|_ {resources: *parameter.resources.nodeAgent | _}
		if parameter.monitoring {serviceMonitor: enabled: *true | _}
	}
	grypeOfflineDB: enabled: *parameter.offline.grypeOfflineDB | _
	// The scheduled scans always run on the schedules given, so the chart never looks up the live CronJob, which
	// Argo CD's render can't.
	kubescapeScheduler: scanSchedule: *parameter.schedule.posture | _
	kubevulnScheduler: scanSchedule:  *parameter.schedule.vulnerabilities | _
	persistence: {
		size: backingStorage: *parameter.storage.size | _
		if parameter.storage.storageClass != _|_ {storageClass: *parameter.storage.storageClass | _}
	}
	customScheduling: *Pods | _
	if parameter.imagePullSecrets != _|_ {imagePullSecrets: *parameter.imagePullSecrets | _}
}

_install: {
	crdNames: [
		"clustersecurityexceptions.kubescape.io", "operatorcommands.kubescape.io", "rules.kubescape.io",
		"securityexceptions.kubescape.io", "servicesscanresults.kubescape.io", "runtimerulealertbindings.kubescape.io",
		"cloudproviderinfos.hostdata.kubescape.cloud", "cniinfos.hostdata.kubescape.cloud",
		"controlplaneinfos.hostdata.kubescape.cloud", "kernelversions.hostdata.kubescape.cloud",
		"kubeletinfos.hostdata.kubescape.cloud", "kubeproxyinfos.hostdata.kubescape.cloud",
		"linuxkernelvariables.hostdata.kubescape.cloud", "linuxsecurityhardeningstatuses.hostdata.kubescape.cloud",
		"openportslists.hostdata.kubescape.cloud", "osreleasefiles.hostdata.kubescape.cloud",
		"clustersandboxpolicies.kubescape.io", "sandboxgatewaynodestatuses.kubescape.io", "sandboxpolicies.kubescape.io",
		"sandboxpolicyclasses.kubescape.io", "sandboxpolicynodestatuses.kubescape.io", "seccompprofiles.kubescape.io",
	]
	name:      "kubescape"
	namespace: _namespace
	chart: {
		source:  "kubescape-operator"
		repoURL: "https://kubescape.github.io/helm-charts"
		version: parameter.version
		// 1.40 is the first chart whose values this addon maps.
		minVersion: "1.40.0"
		majors: [1]
	}
	crdJob: urls: [for f in *_crdFilesFor[_minor] | _crdFilesFor["1.43"] {"\(strings.TrimSuffix(parameter.crdsURL, "/"))/kubescape-operator-\(parameter.version)/\(f)"}]
	// The CRDs Job applies crds/, so the chart installs without it.
	values: _kubescape
	chartsAfter: [_ns.name, for n in _secretSource.componentNames {n}]
	topologies: [_topology]
	if !_migrate.run {
		deploySteps: [for s in _migrate.guardSteps {s},
			if !_multi {name: "deploy", type: "deploy", properties: policies: [_topology, "kubescape-install"]},
			for c in _clusters if _multi {name: "deploy-\(c)", type: "deploy", properties: policies: ["\(_topology)-\(c)", "kubescape-install", "kubescape-values-\(c)"]},
		]
	}
	// The verify Job then waits for the storage's APIService, which every scan writes through.
	ready: after: [for s in _migrate.verifySteps {s}]
}

// The release namespace. The node agent runs privileged with the host's PID namespace, so Pod Security must allow
// it. It goes on disable, after the chart, with the certificates the init containers made in it.
_ns: {
	name: "kubescape-namespace"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "Namespace"
		metadata: {
			name: _namespace
			labels: {
				"pod-security.kubernetes.io/enforce": "privileged"
				"pod-security.kubernetes.io/audit":   "privileged"
				"pod-security.kubernetes.io/warn":    "privileged"
			}
		}
	}, for o in _copy.chartObjects {o & {metadata: namespace: _namespace}}]
}

// The backend's credentials: a kubescape-backend Config or a Secret in vela-system, copied into kubescape by a Job, so
// they never pass through KubeVela; or kept there by External Secrets.
_copy: _secretCopy & {
	#name:      "kubescape"
	#namespace: _namespace
	#secret:    _cloudSecret
	#on:        parameter.chartInstall && _backend && parameter.secretSource == "config"
	#keys: ["account", "accessKey"]
}
_secretSource: {
	if _backend if parameter.secretSource == "external-secrets" {
		secrets: "\(_cloudSecret)": {
			namespace: _namespace
			data: {
				account: {key: parameter.backend.credentials.key, property: parameter.backend.credentials.accountProperty}
				accessKey: {key: parameter.backend.credentials.key, property: parameter.backend.credentials.accessKeyProperty}
			}
		}
	}
}

_migrate: {
	topology: _topology
	// No earlier version of this addon exists, so no upgrade migrates anything.
	from: major: 0
	access: []
	// existing-install lists Deployments in every namespace, for a Kubescape operator or storage under any release,
	// and reads the storage's APIService by name.
	guard: {
		access: [
			{apiGroups: ["apps"], resources: ["deployments"], verbs: ["list"]},
			{apiGroups: ["apiregistration.k8s.io"], resources: ["apiservices"], resourceNames: [_apiService], verbs: ["get"]},
		]
		context: {releaseNamespace: _namespace, release: "kubescape", apiService: _apiService}
	}
	// storage-available reads the APIService and the storage Deployment, by name.
	verify: {
		access: [
			{apiGroups: ["apiregistration.k8s.io"], resources: ["apiservices"], resourceNames: [_apiService], verbs: ["get"]},
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["storage"], verbs: ["get"]},
		]
		context: {namespace: _namespace, apiService: _apiService}
	}
	deploy: [_ns.name, for c in _install.components {c.name}, for c in _copy.components {c.name}, for c in _secretSource.components {c.name}, _view.name, for c in _inUse {c.name}]
}

// Whoever can view a namespace can view the scan summaries of its workloads there; the full manifests, SBOMs and
// profiles stay with those who can read every kind.
_view: {
	name: "kubescape-results-view"
	type: "k8s-objects"
	dependsOn: [for c in _install.components {c.name}]
	properties: objects: [{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRole"
		metadata: {
			name: "kubescape-results-view"
			labels: "rbac.authorization.k8s.io/aggregate-to-view": "true"
		}
		rules: [{
			apiGroups: ["spdx.softwarecomposition.kubescape.io"]
			resources: ["workloadconfigurationscansummaries", "vulnerabilitymanifestsummaries"]
			verbs: ["get", "list", "watch"]
		}]
	}]
}

// _inUse refuses the disable while a ClusterSecurityException exists: an admission policy over deleting its marker
// ConfigMap, with every one as a parameter, so it fails once per exception found and passes when there are none.
// KubeVela deletes the marker first, and nothing it depends on until the marker is gone. A policy's parameters of a
// namespaced kind come from one namespace alone, so a SecurityException in an app's namespace is held instead by
// KubeVela, which refuses the disable while an Application uses the crate.
_guardName: "kubescape-in-use"
_guarded: [
	{kind: "ClusterSecurityException", plural: "clustersecurityexceptions"},
]
// Why goes inside a CEL string in single quotes, so it holds none itself.
let Why = "the kubescape addon still reads it: with Kubescape gone it is kept but nothing honours it. Delete it first, then disable again"
_policies: [for g in _guarded {
	let Name = "\(_guardName)-\(g.plural)"
	objects: [{
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicy"
		metadata: name: Name
		spec: {
			failurePolicy: "Fail"
			paramKind: {apiVersion: "kubescape.io/v1beta1", kind: g.kind}
			matchConstraints: resourceRules: [{
				apiGroups: [""]
				apiVersions: ["v1"]
				resources: ["configmaps"]
				operations: ["DELETE"]
				resourceNames: [_guardName]
			}]
			validations: [{
				expression:        "false"
				messageExpression: "'\(g.kind) ' + params.metadata.name + ' exists: \(Why)'"
			}]
		}
	}, {
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicyBinding"
		metadata: name: Name
		spec: {
			policyName: Name
			validationActions: ["Deny"]
			paramRef: {selector: {}, parameterNotFoundAction: "Allow"}
			matchResources: namespaceSelector: matchLabels: "kubernetes.io/metadata.name": _namespace
		}
	}]
}]
_inUse: [if parameter.chartInstall {
	name: "\(_guardName)-guard"
	type: "k8s-objects"
	dependsOn: [for c in _install.components {c.name}]
	properties: objects: [for p in _policies for o in p.objects {o}]
}, if parameter.chartInstall {
	name: _guardName
	type: "k8s-objects"
	dependsOn: ["\(_guardName)-guard", for c in _install.components {c.name}]
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {name: _guardName, namespace: _namespace}
		data: reason: "Deleting this ConfigMap is refused while any ClusterSecurityException exists: the kubescape addon's disable deletes it before Kubescape"
	}]
}]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			if parameter.chartInstall {_ns},
			for c in _install.components {c},
			for c in _copy.components {c},
			for c in _secretSource.components {c & {dependsOn: [_ns.name]}},
			if parameter.chartInstall {_view},
			for c in _inUse {c},
			for c in _migrate.components {c},
		]
		policies: [
			for p in _install.policies {p},
			for p in _copy.policies {p},
			for p in _migrate.policies {p},
			{
				type: "topology"
				name: _topology
				properties: clusters: _clusters
			},
			for c in _clusters if _multi {
				type: "topology"
				name: "\(_topology)-\(c)"
				properties: clusters: [c]
			},
			for c in _clusters if _multi if parameter.chartInstall {
				type: "override"
				name: "kubescape-values-\(c)"
				properties: components: [{
					name: "kubescape"
					properties: values: clusterName: c
				}]
			},
			if parameter.chartInstall {
				type: "override"
				name: "kubescape-install"
				properties: selector: [_ns.name, for c in _install.components {c.name}, for c in _copy.components {c.name}, for c in _secretSource.components {c.name}, _view.name, for c in _inUse {c.name}]
			},
		]
	}
}
