import (
	"list"
	"strings"
	"vela/builtin"
	"vela/kube"
)

"scan-check": {
	type:        "workflow-step"
	alias:       "Trivy Scan Check"
	description: "Waits until Trivy Operator has scanned the Pods of the Application's components, on each cluster they run on, then fails the workflow, or warns, when their images have vulnerabilities or exposed secrets at or above a severity."
	annotations: category: "Security"
}

template: {
	app: kube.#Read & {
		$params: value: {
			apiVersion: "core.oam.dev/v1beta1"
			kind:       "Application"
			metadata: {name: context.name, namespace: context.namespace}
		}
	}

	// Where each component runs, from the Application's status: one entry per component per cluster.
	_services: *app.$returns.value.status.services | []
	_targets: [
		for s in _services
		let C = [if (*s.cluster | "") != "" {s.cluster}, "local"][0]
		if (*parameter.component | s.name) == s.name
		if list.Contains(*parameter.clusters | [C], C) {
			component: s.name
			cluster:   C
			namespace: *s.namespace | context.namespace
			where: [if C == "local" {s.name}, "\(s.name) on \(C)"][0]
			key: "\(C)/\(*s.namespace | context.namespace)/\(s.name)"
			place: "\(C)/\(*s.namespace | context.namespace)"
		},
	]
	_places: {for t in _targets {(t.place): {cluster: t.cluster, namespace: t.namespace}}}

	#list: {
		_kind:      string
		_cluster:   string
		_namespace: string
		_labels?: {...}
		kube.#List & {
			$params: {
				cluster: [if _cluster != "local" {_cluster}, ""][0]
				resource: {
					apiVersion: [if _kind == "Pod" {"v1"}, "aquasecurity.github.io/v1alpha1"][0]
					kind:       _kind
				}
				filter: {
					namespace: _namespace
					if _labels != _|_ {matchingLabels: _labels}
				}
			}
		}
	}

	pods: {
		for t in _targets {
			(t.key): #list & {_kind: "Pod", _cluster: t.cluster, _namespace: t.namespace, _labels: {
				"app.oam.dev/name":      context.name
				"app.oam.dev/component": t.component
			}}
		}
	}
	vulnerabilityReports: {
		for k, p in _places {(k): #list & {_kind: "VulnerabilityReport", _cluster: p.cluster, _namespace: p.namespace}}
	}
	secretReports: {
		if parameter.secrets for k, p in _places {(k): #list & {_kind: "ExposedSecretReport", _cluster: p.cluster, _namespace: p.namespace}}
	}

	_readErrors: [
		for k, l in vulnerabilityReports if l.$returns != _|_ if l.$returns.err != _|_ {"VulnerabilityReports on \(_places[k].cluster): \(l.$returns.err)"},
		for k, l in secretReports if l.$returns != _|_ if l.$returns.err != _|_ {"ExposedSecretReports on \(_places[k].cluster): \(l.$returns.err)"},
	]
	_podless: [for t in _targets if len(*pods[t.key].$returns.values.items | []) == 0 {t.where}]

	// Each Pod's controller, which trivy scans and owns the reports, or the Pod itself where it has none. Keyed by
	// cluster, namespace and UID.
	_controllers: {
		for t in _targets for p in *pods[t.key].$returns.values.items | []
		let O = [for o in *p.metadata.ownerReferences | [] if (*o.controller | false) {o}, {kind: "Pod", name: p.metadata.name, uid: *p.metadata.uid | p.metadata.name}][0] {
			"\(t.place)/\(O.uid)": {
				target: t
				uid:    O.uid
				kind:   O.kind
				name:   O.name
				containers: [for c in p.spec.containers {c.name}]
				images: {for c in p.spec.containers {(c.name): c.image}}
			}
		}
	}
	// The kinds trivy writes reports for, among those a component's Pods belong to. It writes a CronJob's against the
	// CronJob, so a Job's Pods are named rather than waited on.
	_scannedKinds: ["ReplicaSet", "StatefulSet", "DaemonSet", "ReplicationController", "Pod"]

	#owned: {
		_uid: string
		_items: [...]
		out: [for r in _items for o in *r.metadata.ownerReferences | [] if o.uid == _uid {r}]
	}
	_vulns: {for u, c in _controllers {(u): (#owned & {_uid: c.uid, _items: *vulnerabilityReports[c.target.place].$returns.values.items | []}).out}}
	_secrets: {for u, c in _controllers {(u): (#owned & {_uid: c.uid, _items: *secretReports[c.target.place].$returns.values.items | []}).out}}

	_missing: [
		for u, c in _controllers if list.Contains(_scannedKinds, c.kind) for n in c.containers
		if len([for r in _vulns[u] if (*r.metadata.labels["trivy-operator.container.name"] | "") == n {r}]) == 0 {
			"\(c.target.where): \(c.kind) \(c.name), container \(n)"
		},
	]
	_unscanned: [for u, c in _controllers if !list.Contains(_scannedKinds, c.kind) {"\(c.target.where) (\(c.kind) \(c.name))"}]

	_ranks: {UNKNOWN: 0, LOW: 1, MEDIUM: 2, HIGH: 3, CRITICAL: 4}
	_counts: {CRITICAL: "criticalCount", HIGH: "highCount", MEDIUM: "mediumCount", LOW: "lowCount", UNKNOWN: "unknownCount"}
	_least: [if parameter.failOn != "none" {_ranks[parameter.failOn]}, 0][0]
	_shown: [for s in ["CRITICAL", "HIGH", "MEDIUM", "LOW", "UNKNOWN"] if _ranks[s] >= _least {s}]

	// #finding is one report's line, when it has anything at the least severity shown: the counts, the image, and the
	// first three IDs, worst first.
	#finding: {
		_c: {...}
		_r: {...}
		_secret: bool
		let N = *_r.metadata.labels["trivy-operator.container.name"] | ""
		let Counts = [for s in _shown let n = *_r.report.summary[_counts[s]] | 0 if n > 0 {"\(n) \(s)"}]
		let Items = [if _secret {*_r.report.secrets | []}, *_r.report.vulnerabilities | []][0]
		let Worst = list.SortStable([for i in Items if _ranks[i.severity] != _|_ if _ranks[i.severity] >= _least {i}], {
			x:    {...}
			y:    {...}
			less: _ranks[x.severity] > _ranks[y.severity]
		})
		let IDs = [for i in Worst {[if _secret {i.ruleID}, i.vulnerabilityID][0]}]
		let Total = list.Sum([for s in _shown {*_r.report.summary[_counts[s]] | 0}])
		let What = [if !_secret {""}, if Total == 1 {" secret"}, " secrets"][0]
		let Seen = [if len(IDs) > 0 {" (\(strings.Join(list.Take(IDs, 3), ", ")))"}, ""][0]
		out: [if len(Counts) > 0 {"\(_c.target.where): \(strings.Join(Counts, ", "))\(What) in \(*_c.images[N] | N)\(Seen)"}]
	}
	_lines: [
		for u, c in _controllers for r in _vulns[u] for l in (#finding & {_c: c, _r: r, _secret: false}).out {l},
		for u, c in _controllers for r in _secrets[u] for l in (#finding & {_c: c, _r: r, _secret: true}).out {l},
	]
	_over: parameter.failOn != "none" && len(_lines) > 0

	let Where = list.SortStrings([for w, _ in {for t in _targets {(t.where): true}} {w}])
	let Clean = [if parameter.failOn == "none" {"no findings"}, "no findings at \(parameter.failOn) or above"][0]
	let Unscanned = [if len(_unscanned) > 0 {"; not scanned: \(strings.Join(_unscanned, ", "))"}, ""][0]
	// The step's result as text, for a notification step to send.
	message: [
		if len(_lines) > 0 {strings.Join(_lines, "; ")},
		"\(strings.Join(Where, ", ")): \(Clean)",
	][0] + Unscanned

	// The counts behind the message, summed over every report read.
	summary: {
		for s in ["CRITICAL", "HIGH", "MEDIUM", "LOW", "UNKNOWN"] {
			(strings.ToLower(s)): list.Sum([for u, _ in _controllers for r in _vulns[u] {*r.report.summary[_counts[s]] | 0}])
		}
		secrets: list.Sum([for u, _ in _controllers for r in _secrets[u] for s in ["CRITICAL", "HIGH", "MEDIUM", "LOW"] {*r.report.summary[_counts[s]] | 0}])
		images: list.SortStrings([for i, _ in {for u, c in _controllers for _, im in c.images {(im): true}} {i}])
	}

	let Outcome = [
		if len(_targets) == 0 if parameter.component != _|_ {wait: "waiting for the Application to report where component \(parameter.component) runs"},
		if len(_targets) == 0 {wait: "waiting for the Application to report where its components run"},
		if len(_readErrors) > 0 {wait: "waiting for trivy's \(_readErrors[0])"},
		if len(_podless) > 0 {wait: "waiting for the Pods of \(strings.Join(_podless, ", "))"},
		if len(_missing) > 0 {wait: "waiting for trivy to scan \(strings.Join(_missing, "; "))"},
		if _over if parameter.onFindings == "fail" {fail: message},
		{done: message},
	][0]

	wait: {
		if Outcome.wait != _|_ {do: builtin.#ConditionalWait & {$params: {continue: false, message: Outcome.wait}}}
	}
	failed: {
		if Outcome.fail != _|_ {do: builtin.#Fail & {$params: message: Outcome.fail}}
	}
	done: {
		if Outcome.done != _|_ {do: builtin.#Message & {$params: message: Outcome.done}}
	}

	parameter: {
		// +usage=The component to check. Default: every component of the Application
		// +ui:label=Component
		component?: string
		// +usage=The least severity that counts as a finding: one at or above it fails the step, or warns with onFindings warn. none reports the counts and never fails
		// +ui:label=Fail On
		failOn: *"CRITICAL" | "HIGH" | "MEDIUM" | "LOW" | "none"
		// +usage=Count the secrets trivy finds baked into the images, from its ExposedSecretReports, as well as their vulnerabilities
		// +ui:label=Exposed Secrets
		secrets: *true | bool
		// +usage=What a finding does: fail stops the workflow; warn lets it carry on, with the findings in the step's message
		// +ui:label=On Findings
		onFindings: *"fail" | "warn"
		// +usage=Check only the clusters named, among those the component runs on. Default: each cluster it runs on
		// +ui:label=Clusters
		// +ui:optionsFrom=clusters
		clusters?: [...string]
	}
}
