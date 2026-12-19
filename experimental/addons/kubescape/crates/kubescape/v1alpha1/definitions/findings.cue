import (
	"list"
	"strings"
	"vela/kube"
)

findings: {
	type:        "source"
	alias:       "Kubescape Findings"
	description: "The latest Kubescape scans of another Application's component: failed posture controls by severity, vulnerabilities per severity, and each container's image by digest, so a component can wait for, or refuse, what scanned badly. Reads the summaries on the hub."
}

template: {
	schema: {
		scanned: int
		posture: {
			failed:   int
			critical: int
			high:     int
			medium:   int
			low:      int
			controls: [...string]
		}
		vulnerabilities: {
			critical:   int
			high:       int
			medium:     int
			low:        int
			negligible: int
			unknown:    int
		}
		images: [...{
			container: string
			image:     string
			digest:    string
		}]
		clean: bool
	}

	// A scan changes at most once a schedule; a read that fails keeps the last answer.
	storage: {
		storageTTL:     "5m"
		onStaleFailure: "use-stale"
	}

	parameter: {
		// +usage=The Application whose component to read
		// +ui:label=Application
		app: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The component within it
		// +ui:label=Component
		component: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The namespace the component's workloads run in. Default: the reading Application's own
		// +ui:label=Namespace
		namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Refuse the source while the component has a failed posture control or a vulnerability at or above this severity, so whatever reads it keeps its last clean answer. Default: refuse nothing, and give clean as no critical finding
		// +ui:label=Fail On
		failOn?: "critical" | "high" | "medium" | "low"
	}

	_ns:   *parameter.namespace | context.namespace
	_what: "\(_ns)/\(parameter.app) component \(parameter.component)"
	_labels: {"app.oam.dev/name": parameter.app, "app.oam.dev/component": parameter.component}

	// The template holds no definitions (#name): KubeVela's admission check compiles a source's definitions beside
	// its parameter block, without the imports or fields they'd read.
	_deployments: kube.#List & {$params: {resource: {apiVersion: "apps/v1", kind: "Deployment"}, filter: {namespace: _ns, matchingLabels: _labels}}}
	_statefulSets: kube.#List & {$params: {resource: {apiVersion: "apps/v1", kind: "StatefulSet"}, filter: {namespace: _ns, matchingLabels: _labels}}}
	_daemonSets: kube.#List & {$params: {resource: {apiVersion: "apps/v1", kind: "DaemonSet"}, filter: {namespace: _ns, matchingLabels: _labels}}}
	_cronJobs: kube.#List & {$params: {resource: {apiVersion: "batch/v1", kind: "CronJob"}, filter: {namespace: _ns, matchingLabels: _labels}}}

	// The component's workloads, as Kubescape names them: kind in lower case, and name.
	_workloads: [for l in [_deployments, _statefulSets, _daemonSets, _cronJobs] for w in *l.$returns.items | [] {
		kind: strings.ToLower(w.kind)
		name: w.metadata.name
	}]

	_posture: kube.#List & {$params: {
		resource: {apiVersion: "spdx.softwarecomposition.kubescape.io/v1beta1", kind: "WorkloadConfigurationScanSummary"}
		filter: namespace: _ns
	}}
	_vulns: kube.#List & {$params: {
		resource: {apiVersion: "spdx.softwarecomposition.kubescape.io/v1beta1", kind: "VulnerabilityManifestSummary"}
		filter: namespace: _ns
	}}

	// The component's summaries, found by the workload labels Kubescape puts on them, then each read by name: its
	// storage lists summaries with their counts emptied.
	_names: [for w in _workloads {"\(w.kind)/\(w.name)"}]
	_listed: {
		for kind, l in {WorkloadConfigurationScanSummary: _posture, VulnerabilityManifestSummary: _vulns} for x in *l.$returns.items | []
		let L = *x.metadata.labels | {}
		if list.Contains(_names, "\(strings.ToLower(*L["kubescape.io/workload-kind"] | ""))/\(*L["kubescape.io/workload-name"] | "")") {
			"\(kind)/\(x.metadata.name)": {
				name:     x.metadata.name
				workload: "\(strings.ToLower(L["kubescape.io/workload-kind"]))/\(L["kubescape.io/workload-name"])"
				context:  *L["kubescape.io/context"] | "non-filtered"
			}
		}
	}
	_postureListed: [for k, x in _listed if strings.HasPrefix(k, "WorkloadConfigurationScanSummary/") {x.name}]
	// The image's own scan, not the copy filtered to what the node agent saw loaded.
	_vulnsListed: [for k, x in _listed if strings.HasPrefix(k, "VulnerabilityManifestSummary/") if x.context == "non-filtered" {x.name}]
	_postureGet: {for n in _postureListed {(n): kube.#Get & {$params: resource: {
		apiVersion: "spdx.softwarecomposition.kubescape.io/v1beta1"
		kind:       "WorkloadConfigurationScanSummary"
		metadata: {name: n, namespace: _ns}
	}}}}
	_vulnsGet: {for n in _vulnsListed {(n): kube.#Get & {$params: resource: {
		apiVersion: "spdx.softwarecomposition.kubescape.io/v1beta1"
		kind:       "VulnerabilityManifestSummary"
		metadata: {name: n, namespace: _ns}
	}}}}
	_postureOf: [for n in _postureListed {_postureGet[n].$returns}]
	_vulnsOf: [for n in _vulnsListed {_vulnsGet[n].$returns}]
	_scannedNames: [for k, x in _listed if strings.HasPrefix(k, "WorkloadConfigurationScanSummary/") {x.workload}]
	_missing: [for n in _names if !list.Contains(_scannedNames, n) {strings.Replace(n, "/", " ", 1)}]

	_ranks: {low: 1, medium: 2, high: 3, critical: 4}
	_least: [if parameter.failOn != _|_ {_ranks[parameter.failOn]}, _ranks.critical][0]
	_atLeast: [for s in ["critical", "high", "medium", "low"] if _ranks[s] >= _least {s}]

	_p: {
		for s in ["critical", "high", "medium", "low"] {
			(s): list.Sum([for x in _postureOf if x.spec.severities != _|_ if x.spec.severities != null {*x.spec.severities[s] | 0}])
		}
	}
	_v: {
		for s in ["critical", "high", "medium", "low", "negligible", "unknown"] {
			(s): list.Sum([for x in _vulnsOf if x.spec.severities != _|_ if x.spec.severities != null if x.spec.severities[s] != _|_ if x.spec.severities[s] != null {*x.spec.severities[s].all | 0}])
		}
	}
	_foundP: [for s in _atLeast if _p[s] > 0 {"\(_p[s]) \(s)"}]
	_foundV: [for s in _atLeast if _v[s] > 0 {"\(_v[s]) \(s)"}]
	_found: [
		if len(_foundP) > 0 {"failed posture controls: \(strings.Join(_foundP, ", "))"},
		if len(_foundV) > 0 {"vulnerabilities: \(strings.Join(_foundV, ", "))"},
	]

	errs: [
		if _deployments.$returns != _|_ if _statefulSets.$returns != _|_ if _daemonSets.$returns != _|_ if _cronJobs.$returns != _|_ if len(_workloads) == 0 {
			"\(_what) has no Deployment, StatefulSet, DaemonSet or CronJob"
		},
		if len(_workloads) > 0 if len(_missing) > 0 {"Kubescape hasn't scanned \(_what) yet: \(strings.Join(_missing, ", "))"},
		if parameter.failOn != _|_ if len(_missing) == 0 if len(_found) > 0 {
			"\(_what) has \(strings.Join(_found, "; ")), at or above \(parameter.failOn)"
		},
	]

	output: {
		scanned: len(_postureOf)
		posture: {
			failed: list.Sum([for s in ["critical", "high", "medium", "low"] {_p[s]}])
			_p
			controls: list.SortStrings([for x in _postureOf if x.spec.controls != _|_ if x.spec.controls != null for id, c in x.spec.controls if (*c.status.status | "") == "failed" {id}])
		}
		vulnerabilities: _v
		images: [for x in _vulnsOf {
			container: *x.metadata.labels["kubescape.io/workload-container-name"] | ""
			image:     *x.metadata.annotations["kubescape.io/image-tag"] | ""
			digest:    *x.metadata.annotations["kubescape.io/image-id"] | ""
		}]
		clean: len(_found) == 0
	}
}
