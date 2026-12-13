package main

import (
	"encoding/json"
	"regexp"
	"strconv"
	"strings"
)

// The CRDs the chart ships in crds/, as the operator's repository keeps them at each release tag, the same 12 from
// 0.23.0 on.
_crdPlurals: [
	"clustercompliancereports",
	"clusterconfigauditreports",
	"clusterinfraassessmentreports",
	"clusterrbacassessmentreports",
	"clustersbomreports",
	"clustervulnerabilityreports",
	"configauditreports",
	"exposedsecretreports",
	"infraassessmentreports",
	"rbacassessmentreports",
	"sbomreports",
	"vulnerabilityreports",
]

// The Trivy Operator release a chart carries, where it breaks the rule below. Chart 0.N.p carries Trivy Operator
// 0.(N-2).p from 0.25.0 on.
_appVersions: [string]: string
_appVersions: {}

let Chart = "^0\\.([0-9]+)\\.([0-9]+)$"
_appVersion: [
	if _appVersions[parameter.version] != _|_ {_appVersions[parameter.version]},
	if parameter.version =~ Chart {
		let M = regexp.FindSubmatch(Chart, parameter.version)
		"0.\(strconv.Atoi(M[1])-2).\(M[2])"
	},
	// Anything else is refused by the shared install, naming the version.
	parameter.version,
][0]

_severities: ["UNKNOWN", "LOW", "MEDIUM", "HIGH", "CRITICAL"]
_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]

_trivy: {
	// The release's objects keep the names a release called trivy-operator gives them, whatever releaseName says.
	fullnameOverride: *"trivy-operator" | _
	if parameter.targetNamespaces != _|_ {targetNamespaces: *strings.Join(parameter.targetNamespaces, ",") | _}
	if parameter.excludeNamespaces != _|_ {excludeNamespaces: *strings.Join(parameter.excludeNamespaces, ",") | _}
	operator: {
		vulnerabilityScannerEnabled:   *parameter.scanners.vulnerabilities | _
		exposedSecretScannerEnabled:   *parameter.scanners.exposedSecrets | _
		configAuditScannerEnabled:     *parameter.scanners.configAudit | _
		rbacAssessmentScannerEnabled:  *parameter.scanners.rbacAssessment | _
		infraAssessmentScannerEnabled: *parameter.scanners.infraAssessment | _
		clusterComplianceEnabled:      *parameter.scanners.clusterCompliance | _
		sbomGenerationEnabled:         *parameter.scanners.sbom | _
		scannerReportTTL:              *parameter.rescanInterval | _
		scanJobsConcurrentLimit:       *parameter.concurrentScans | _
		scanJobTimeout:                *parameter.scanJobTimeout | _
		builtInTrivyServer:            *(parameter.server != _|_) | _
	}
	trivyOperator: {
		// A report and the operator's metrics carry these labels of what was scanned, which KubeVela puts on every
		// workload: so they name the Application and component.
		reportResourceLabels: *"app.oam.dev/name,app.oam.dev/component" | _
		if parameter.excludeImages != _|_ {excludeImages: *strings.Join(parameter.excludeImages, ",") | _}
		if parameter.skipLabels != _|_ {skipResourceByLabels: *strings.Join(parameter.skipLabels, ",") | _}
		if parameter.nodeSelector != _|_ {scanJobNodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {scanJobTolerations: *parameter.tolerations | _}
		if parameter.affinity != _|_ {scanJobAffinity: *parameter.affinity | _}
		if parameter.priorityClassName != _|_ {scanJobPodPriorityClassName: *parameter.priorityClassName | _}
		// Trivy reads the image's files from inside the scan Job's container, which needs root for every file.
		if parameter.scanMode == "filesystem" {scanJobPodTemplateContainerSecurityContext: runAsUser: *0 | _}
	}
	trivy: {
		command:       *parameter.scanMode | _
		ignoreUnfixed: *parameter.ignoreUnfixed | _
		severity:      *strings.Join([for i, s in _severities if i >= _minRank {s}], ",") | _
		existingSecret: *parameter.existingSecret | _
		if parameter.ignoreVulnerabilities != _|_ {ignoreFile: *parameter.ignoreVulnerabilities | _}
		if parameter.server != _|_ {
			storageSize: *parameter.server.storageSize | _
			if parameter.server.storageClassName != _|_ {storageClassName: *parameter.server.storageClassName | _}
		}
		resources: {
			if parameter.scanJobResources != _|_ {
				if parameter.scanJobResources.requests != _|_ {requests: *parameter.scanJobResources.requests | _}
				if parameter.scanJobResources.limits != _|_ if parameter.scanJobResources.limits.cpu != _|_ {
					limits: cpu: *parameter.scanJobResources.limits.cpu | _
				}
			}
			// The chart's 500M is less than Trivy's database download takes, and the operator doesn't retry a scan Job
			// killed for it until the workload changes.
			limits: memory: *_scanJobMemory | _
		}
		if parameter.databaseRegistry != _|_ {
			dbRegistry:     *parameter.databaseRegistry | _
			javaDbRegistry: *parameter.databaseRegistry | _
		}
		if parameter.imagePullSecrets != _|_ if len(parameter.imagePullSecrets) > 0 {image: imagePullSecret: *parameter.imagePullSecrets[0] | _}
	}
	compliance: {
		specs: *parameter.compliance.specs | _
		cron:  *parameter.compliance.schedule | _
	}
	serviceMonitor: enabled: *parameter.monitoring | _
	if _registry != "" {global: image: registry: *_registry | _}
	if parameter.databaseRegistry != _|_ {policiesBundle: registry: *parameter.databaseRegistry | _}
	if parameter.imagePullSecrets != _|_ {
		image: pullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _
		if len(parameter.imagePullSecrets) > 0 {nodeCollector: imagePullSecret: *parameter.imagePullSecrets[0] | _}
	}
	if parameter.resources != _|_ {resources: *parameter.resources | _}
	if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
	if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
	if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
	if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
}
_scanJobMemory: [
	if parameter.scanJobResources != _|_ if parameter.scanJobResources.limits != _|_ if parameter.scanJobResources.limits.memory != _|_ {
		parameter.scanJobResources.limits.memory
	},
	"1Gi",
][0]
_minRank: [for i, s in _severities if s == parameter.minSeverity {i}][0]

_install: {
	// The CRDs the chart installs, for the owners check to read by name.
	crdNames: [for p in _crdPlurals {"\(p).aquasecurity.github.io"}]

	name:      "trivy-operator"
	namespace: parameter.namespace
	chart: {
		source:  "trivy-operator"
		repoURL: "https://aquasecurity.github.io/helm-charts"
		version: parameter.version
		// From 0.25.0 every chart carries the operator its version names by the rule above, with the 12 CRD files and
		// every value the parameters set.
		minVersion: "0.25.0"
		majors: [0]
	}
	values: _trivy
	// The CRDs Job applies the CRDs on every installer: the chart's are in crds/, which Helm never upgrades.
	crdJob: urls: [for p in _crdPlurals {"\(strings.TrimSuffix(parameter.crdsURL, "/"))/v\(_appVersion)/deploy/helm/crds/aquasecurity.github.io_\(p).yaml"}]
	topologies: ["deploy-trivy-operator"]
}

// The reports trivy writes for what it scans, which VelaUX's resource tree shows under it: a built-in workload, or a
// Pod whose controller isn't one, such as a RayCluster's. Trivy writes them, not KubeVela, so the tree finds them only
// through these rules, added to the built-in children of each kind.
_relation: {
	name: "trivy-operator-relation"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name:      "trivy-operator-relation"
			namespace: "vela-system"
			labels: {
				"rules.oam.dev/resources":       "true"
				"rules.oam.dev/resource-format": "json"
			}
		}
		data: rules: json.Marshal([for k in [["apps", "ReplicaSet"], ["apps", "StatefulSet"], ["apps", "DaemonSet"], ["", "Pod"]] {
			parentResourceType: {group: k[0], kind: k[1]}
			childrenResourceType: [for r in ["VulnerabilityReport", "ExposedSecretReport", "ConfigAuditReport"] {
				apiVersion: "aquasecurity.github.io/v1alpha1"
				kind:       r
			}]
		}])
	}]
}

_migrate: {
	topology: "deploy-trivy-operator"
	// 3.1.2 installed the chart through the fluxcd addon on each cluster, under a release name of Flux's making.
	from: major: 3
	if _migrate.fromEarlier if parameter.chartInstall if !parameter.migration.enabled {
		_refuse: "upgrading from trivy-operator 3.1.2, whose Flux release \(parameter.namespace)-aqua-trivy-system-helm holds the ClusterRoles, ConfigMaps and Secrets the new chart makes, so it can't install beside it. Set migration.enabled=true for the addon to uninstall it first, as Trivy Operator advises for any upgrade, or disable 3.1.2 first and enable this version fresh": true & false
	}
	// The old HelmRelease, which the uninstall deletes, and Flux's helm-controller, which must be running to uninstall
	// the release it holds.
	access: [
		{apiGroups: ["helm.toolkit.fluxcd.io"], resources: ["helmreleases"], resourceNames: ["aqua-trivy-system-helm"], verbs: ["get", "delete"]},
		{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["fluxcd-helm-controller", "helm-controller"], verbs: ["get"]},
	]
}

// The migrations read 3.1.2's HelmRelease in the namespace the release goes to.
_previousNamespace: *"trivy-system" | string
if context.addon != _|_ if context.addon.previousParameters != _|_ if context.addon.previousParameters.namespace != _|_ {
	_previousNamespace: context.addon.previousParameters.namespace
}
if _migrate.fromEarlier if parameter.chartInstall if _previousNamespace != parameter.namespace {
	_refuseNamespace: "3.1.2 runs Trivy Operator in \(_previousNamespace): upgrade with namespace=\(_previousNamespace), and move it afterwards": true & false
}

_chartNames: [for c in _install.components {c.name}]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, for c in _migrate.components {c}, _relation]
		policies: [for p in _install.policies {p}, for p in _migrate.policies {p}, {
			type: "topology"
			name: "deploy-trivy-operator"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}, {
			// VelaUX reads the resource tree rules on the hub, wherever the operator runs.
			type: "topology"
			name: "deploy-trivy-operator-hub"
			properties: clusters: ["local"]
		}, if len(_chartNames) > 0 {
			type: "override"
			name: "trivy-operator-chart"
			properties: selector: _chartNames
		}, {
			type: "override"
			name: "trivy-operator-hub"
			properties: selector: [_relation.name]
		}]
		workflow: steps: _install.steps
	}
}

_hubStep: {
	name: "deploy-hub"
	type: "deploy"
	properties: policies: ["deploy-trivy-operator-hub", "trivy-operator-hub"]
}

// The chart deploys where deploy-trivy-operator places it, the tree rules on the hub. While the migrations run, their
// phases are the deploy steps, and the hub's follows them.
if !_migrate.run {
	_install: deploySteps: [if len(_chartNames) > 0 {
		name: "deploy"
		type: "deploy"
		properties: policies: ["deploy-trivy-operator", "trivy-operator-chart"]
	}, _hubStep]
}
if _migrate.run {
	_install: ready: after: [_hubStep]
}
