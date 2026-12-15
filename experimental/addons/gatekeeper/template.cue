package main

import (
	"list"
	"strconv"
	"strings"
)

// The CRD files under the chart's crds/ at each Gatekeeper minor this addon knows: 3.24 adds AuditTrigger's.
_crdFiles: {
	"3.23": ["assign", "assignimage", "assignmetadata", "config", "configpodstatus", "connection", "connectionpodstatus", "constraintpodstatus", "constrainttemplate", "constrainttemplatepodstatus", "expansiontemplate", "expansiontemplatepodstatus", "modifyset", "mutatorpodstatus", "provider", "providerpodstatus", "syncset"]
	"3.24": ["assign", "assignimage", "assignmetadata", "audittrigger", "config", "configpodstatus", "connection", "connectionpodstatus", "constraintpodstatus", "constrainttemplate", "constrainttemplatepodstatus", "expansiontemplate", "expansiontemplatepodstatus", "modifyset", "mutatorpodstatus", "provider", "providerpodstatus", "syncset"]
}

// The CRDs those files hold, by name, for the owners check.
_crdNames: {
	"3.23": [
		"assign.mutations.gatekeeper.sh",
		"assignimage.mutations.gatekeeper.sh",
		"assignmetadata.mutations.gatekeeper.sh",
		"configpodstatuses.status.gatekeeper.sh",
		"configs.config.gatekeeper.sh",
		"connectionpodstatuses.status.gatekeeper.sh",
		"connections.connection.gatekeeper.sh",
		"constraintpodstatuses.status.gatekeeper.sh",
		"constrainttemplatepodstatuses.status.gatekeeper.sh",
		"constrainttemplates.templates.gatekeeper.sh",
		"expansiontemplate.expansion.gatekeeper.sh",
		"expansiontemplatepodstatuses.status.gatekeeper.sh",
		"modifyset.mutations.gatekeeper.sh",
		"mutatorpodstatuses.status.gatekeeper.sh",
		"providerpodstatuses.status.gatekeeper.sh",
		"providers.externaldata.gatekeeper.sh",
		"syncsets.syncset.gatekeeper.sh",
	]
	"3.24": list.SortStrings([for n in _crdNames["3.23"] {n}, "audittriggers.audit.gatekeeper.sh"])
}

// _mm is the version's major and minor, where it has them.
_mm: [if parameter.version =~ "^[0-9]+\\.[0-9]+\\." {[for x in strings.Split(parameter.version, ".")[0:2] {strconv.Atoi(x)}]}, [0, 0]][0]
_newer: _mm[0] > 3 || (_mm[0] == 3 && _mm[1] > 24)
// A minor the addon doesn't list takes 3.24's files, so the URLs build while the version is refused.
_minor: [if _crdFiles["\(_mm[0]).\(_mm[1])"] != _|_ {"\(_mm[0]).\(_mm[1])"}, "3.24"][0]

// A minor the addon doesn't list may ship other CRD files.
if parameter.chartInstall if _newer if _mm[0] == 3 {
	_refuseNewer: "Gatekeeper \(parameter.version) is newer than this addon knows: it applies the CRDs of Gatekeeper 3.23 and 3.24 only. Upgrade the addon for a later Gatekeeper": true & false
}

_registry: [if parameter.imageRegistry != _|_ {"\(strings.TrimSuffix(parameter.imageRegistry, "/"))/"}, ""][0]
_pullSecrets: [if parameter.imagePullSecrets != _|_ {[for n in parameter.imagePullSecrets {name: n}]}, []][0]

// What every pod and hook Job the chart runs takes from the Pods parameters.
_placement: {
	if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
	if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
	if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
}
_deployment: _placement & {
	if parameter.resources != _|_ {resources: *parameter.resources | _}
	if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
}
_hookImage: {
	_repository: string
	if _registry != "" {repository: *"\(_registry)\(_repository)" | _}
	if len(_pullSecrets) > 0 {pullSecrets: *_pullSecrets | _}
}

// Every write a constraint matches is sent to Gatekeeper, but KubeVela's ResourceTrackers, which are cluster scoped
// and so out of reach of the namespace exemptions: a constraint over every kind would otherwise stop every
// Application, vela-system's addons included. A CEL template's generated ValidatingAdmissionPolicy takes the same
// condition.
_trackers: [{name: "not-kubevela-resourcetrackers", expression: "!(request.resource.group == 'core.oam.dev' && request.resource.resource == 'resourcetrackers')"}]
_exempt: {"kubernetes.io/metadata.name": parameter.excludeNamespaces}

_install: {
	name:      "gatekeeper"
	namespace: "gatekeeper-system"
	chart: {
		source:  "gatekeeper"
		repoURL: "https://open-policy-agent.github.io/gatekeeper/charts"
		version: parameter.version
		// The oldest minor Gatekeeper supports, and the first whose CRD files the addon lists.
		minVersion: "3.23.0"
		majors: [3]
		// Gatekeeper's cert rotator writes the webhooks' caBundle and the serving certificate's Secret.
		ignoreDifferences: [
			{group: "admissionregistration.k8s.io", kind: "ValidatingWebhookConfiguration", jqPathExpressions: [".webhooks[]?.clientConfig.caBundle"]},
			{group: "admissionregistration.k8s.io", kind: "MutatingWebhookConfiguration", jqPathExpressions: [".webhooks[]?.clientConfig.caBundle"]},
			{group: "", kind: "Secret", name: "gatekeeper-webhook-server-cert", jqPathExpressions: [".data"]},
		]
	}
	// The chart's crds/ never install: the CRDs Job applies them on every installer.
	keepCRDs: true
	crdJob: urls: [for f in _crdFiles[_minor] {"\(strings.TrimSuffix(parameter.crdsURL, "/"))/v\(parameter.version)/charts/gatekeeper/crds/\(f)-customresourcedefinition.yaml"}]
	crdNames: _crdNames[_minor]
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		upgradeCRDs: enabled: *false | _
		replicas: *parameter.replicas | _
		// The chart always renders the controller manager's PodDisruptionBudget, which with one replica allows no drain.
		if parameter.replicas == 1 {pdb: controllerManager: minAvailable: *0 | _}
		validatingWebhookFailurePolicy: *parameter.failurePolicy | _
		if len(parameter.excludeNamespaces) > 0 {
			validatingWebhookExemptNamespacesLabels: *_exempt | _
			mutatingWebhookExemptNamespacesLabels:   *_exempt | _
			controllerManager: exemptNamespaces: *parameter.excludeNamespaces | _
		}
		validatingWebhookMatchConditions: *_trackers | _
		mutatingWebhookMatchConditions:   *_trackers | _
		disableMutation: *!parameter.mutation | _
		auditInterval:   *parameter.auditInterval | _
		if _registry != "" || len(_pullSecrets) > 0 {
			image: _hookImage & {_repository: "openpolicyagent/gatekeeper"}
			postInstall: {
				labelNamespace: image: _hookImage & {_repository: "openpolicyagent/gatekeeper-crds"}
				probeWebhook: image: _hookImage & {_repository: "curlimages/curl"}
			}
			preUninstall: deleteWebhookConfigurations: image: _hookImage & {_repository: "openpolicyagent/gatekeeper-crds"}
		}
		controllerManager: _deployment
		audit:             _deployment
		if len(_placement) > 0 {
			postInstall:  _placement
			preUninstall: _placement
		}
	}
}

// Gatekeeper's Config, a singleton in its own namespace: the excluded namespaces kept out of audit, and the kinds
// synced for referential templates. After the chart, which makes the namespace.
_config: {
	name: "gatekeeper-config"
	type: "k8s-objects"
	dependsOn: [_install.name]
	properties: objects: [{
		apiVersion: "config.gatekeeper.sh/v1alpha1"
		kind:       "Config"
		metadata: {name: "config", namespace: _install.namespace}
		spec: {
			if len(parameter.excludeNamespaces) > 0 {
				match: [{excludedNamespaces: parameter.excludeNamespaces, processes: ["*"]}]
			}
			if parameter.sync != _|_ {
				sync: syncOnly: [for s in parameter.sync {group: s.group, version: s.version, kind: s.kind}]
			}
		}
	}]
}

// The library templates picked, each once. The addon owns them, so disabling it deletes them, and with each its
// constraints' CRD, its constraints and any ValidatingAdmissionPolicy generated for it.
_bundled: [if parameter.library.bundles != _|_ for b in parameter.library.bundles for t in _libraryBundles[b] {t}]
_picked: [if parameter.library.templates != _|_ for t in parameter.library.templates {t}]
_templates: list.SortStrings([for i, t in list.Concat([_bundled, _picked]) if !list.Contains(list.Slice(list.Concat([_bundled, _picked]), 0, i), t) {t}])
_library: [string]: {...}
_libraryComponent: {
	name: "gatekeeper-library"
	type: "k8s-objects"
	dependsOn: _install._crds.first
	properties: objects: [for t in _templates {_library[t]}]
}

_monitoring: {
	name: "gatekeeper-monitoring"
	type: "k8s-objects"
	dependsOn: [_install.name]
	properties: objects: [{
		apiVersion: "monitoring.coreos.com/v1"
		kind:       "PodMonitor"
		metadata: {name: "gatekeeper", namespace: _install.namespace}
		spec: {
			selector: matchLabels: "gatekeeper.sh/system": "yes"
			podMetricsEndpoints: [{port: "metrics"}]
		}
	}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _install.components {c},
			if parameter.chartInstall {_config},
			if parameter.chartInstall if len(_templates) > 0 {_libraryComponent},
			if parameter.chartInstall if parameter.monitoring {_monitoring},
		]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-gatekeeper"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
