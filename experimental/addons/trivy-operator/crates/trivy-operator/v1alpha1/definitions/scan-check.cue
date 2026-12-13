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

	// The template holds no definitions (#name): an output's valueFrom is read from the step's value written out and
	// compiled again, which leaves a definition's hidden fields unresolved.
	pods: {
		for t in _targets {
			(t.key): kube.#List & {$params: {
				cluster: [if t.cluster != "local" {t.cluster}, ""][0]
				resource: {apiVersion: "v1", kind: "Pod"}
				filter: {
					namespace: t.namespace
					matchingLabels: {"app.oam.dev/name": context.name, "app.oam.dev/component": t.component}
				}
			}}
		}
	}
	vulnerabilityReports: {
		for k, p in _places {
			(k): kube.#List & {$params: {
				cluster: [if p.cluster != "local" {p.cluster}, ""][0]
				resource: {apiVersion: "aquasecurity.github.io/v1alpha1", kind: "VulnerabilityReport"}
				filter: namespace: p.namespace
			}}
		}
	}
	secretReports: {
		if parameter.secrets for k, p in _places {
			(k): kube.#List & {$params: {
				cluster: [if p.cluster != "local" {p.cluster}, ""][0]
				resource: {apiVersion: "aquasecurity.github.io/v1alpha1", kind: "ExposedSecretReport"}
				filter: namespace: p.namespace
			}}
		}
	}

	_readErrors: [
		for k, l in vulnerabilityReports if l.$returns != _|_ if l.$returns.err != _|_ {"VulnerabilityReports on \(_places[k].cluster): \(l.$returns.err)"},
		for k, l in secretReports if l.$returns != _|_ if l.$returns.err != _|_ {"ExposedSecretReports on \(_places[k].cluster): \(l.$returns.err)"},
	]
	_podless: [for t in _targets if len(*pods[t.key].$returns.values.items | []) == 0 {t.where}]

	// What trivy scans for each Pod and owns the reports: its controller where that's a built-in workload, and the Pod
	// itself otherwise, a bare Pod or one a custom controller such as a RayCluster runs. Keyed by cluster, namespace and
	// UID.
	_builtIn: ["ReplicaSet", "StatefulSet", "DaemonSet", "ReplicationController", "Job"]
	_controllers: {
		for t in _targets for p in *pods[t.key].$returns.values.items | []
		let O = [for o in *p.metadata.ownerReferences | [] if (*o.controller | false) if list.Contains(_builtIn, o.kind) {o}, {kind: "Pod", name: p.metadata.name, uid: *p.metadata.uid | p.metadata.name}][0] {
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

	// Each controller's reports, by their owner reference.
	_vulns: {
		for u, c in _controllers {
			(u): [for r in *vulnerabilityReports[c.target.place].$returns.values.items | [] if len([for o in *r.metadata.ownerReferences | [] if o.uid == c.uid {o}]) > 0 {r}]
		}
	}
	_secrets: {
		for u, c in _controllers {
			(u): [for r in *secretReports[c.target.place].$returns.values.items | [] if len([for o in *r.metadata.ownerReferences | [] if o.uid == c.uid {o}]) > 0 {r}]
		}
	}

	_missing: [
		for k, c in _controllers if list.Contains(_scannedKinds, c.kind) for n in c.containers
		if len([for r in _vulns[k] if (*r.metadata.labels["trivy-operator.container.name"] | "") == n {r}]) == 0 {
			u:    k
			text: "\(c.target.where): \(c.kind) \(c.name), container \(n)"
		},
	]

	// trivy's scan Jobs, read only while a report is missing, to say when one failed. The operator deletes a finished
	// Job at once, unless the chart's scanJobTTL keeps it, and gives each workload's Job the same name every time, so a
	// failure shows on the Job itself or, while trivy runs it again, in the events on its name.
	_waiting: {for m in _missing {(m.u): _controllers[m.u]}}
	scanJobs: {
		for cl, _ in {for _, c in _waiting {(c.target.cluster): true}} {
			(cl): kube.#List & {$params: {
				cluster: [if cl != "local" {cl}, ""][0]
				resource: {apiVersion: "batch/v1", kind: "Job"}
				filter: matchingLabels: "app.kubernetes.io/managed-by": "trivy-operator"
			}}
		}
	}
	_jobOf: {
		for u, c in _waiting
		let Jobs = [for j in *scanJobs[c.target.cluster].$returns.values.items | []
			let L = *j.metadata.labels | {}
			if (*L["trivy-operator.resource.kind"] | "") == c.kind
			if (*L["trivy-operator.resource.name"] | "") == c.name
			if (*L["trivy-operator.resource.namespace"] | "") == c.target.namespace {j}]
		if len(Jobs) > 0 {
			(u): {job: Jobs[0], place: "\(c.target.cluster)/\(Jobs[0].metadata.namespace)"}
		}
	}
	scanJobEvents: {
		for _, j in _jobOf {
			(j.place): kube.#List & {$params: {
				cluster: [if j.place !~ "^local/" {strings.Split(j.place, "/")[0]}, ""][0]
				resource: {apiVersion: "v1", kind: "Event"}
				filter: namespace: j.job.metadata.namespace
			}}
		}
	}
	_failures: {
		for u, j in _jobOf
		let Name = j.job.metadata.name
		let Conditions = [for x in *j.job.status.conditions | [] if x.type == "Failed" if x.status == "True" {
			reason: *x.reason | "", message: *x.message | x.type
		}]
		let Events = [for e in *scanJobEvents[j.place].$returns.values.items | []
			if (*e.involvedObject.kind | "") == "Job" if (*e.involvedObject.name | "") == Name
			if list.Contains(["DeadlineExceeded", "BackoffLimitExceeded"], *e.reason | "") {
				reason: e.reason, message: *e.message | e.reason, count: *e.count | 1
			}]
		let All = [for x in Conditions {x}, for e in Events {e}]
		let S = *j.job.spec.activeDeadlineSeconds | 0
		if len(All) > 0 {
			(u): {
				job:       "\(Name) in \(j.job.metadata.namespace)"
				timedOut:  len([for f in All if f.reason == "DeadlineExceeded" {f}]) > 0
				times:     list.Max([len(Conditions), list.Sum([for e in Events {e.count}])])
				message:   All[0].message
				deadline: [if S > 0 && rem(S, 3600) == 0 {"\(div(S, 3600))h"}, if S > 0 && rem(S, 60) == 0 {"\(div(S, 60))m"}, "\(S)s"][0]
			}
		}
	}
	_timedOut: [for u, f in _failures if f.timedOut {
		"trivy's scan of \(_controllers[u].target.where): \(_controllers[u].kind) \(_controllers[u].name) timed out after \(f.deadline) (Job \(f.job))"
	}]
	_failed: [for u, f in _failures if !f.timedOut {
		let Times = [if f.times == 1 {"once"}, "\(f.times) times"][0]
		"scan Job \(f.job) failed \(Times) (\(f.message))"
	}]
	_unscanned: [for u, c in _controllers if !list.Contains(_scannedKinds, c.kind) {"\(c.target.where) (\(c.kind) \(c.name))"}]

	_ranks: {UNKNOWN: 0, LOW: 1, MEDIUM: 2, HIGH: 3, CRITICAL: 4}
	_counts: {CRITICAL: "criticalCount", HIGH: "highCount", MEDIUM: "mediumCount", LOW: "lowCount", UNKNOWN: "unknownCount"}
	_least: [if parameter.failOn != "none" {_ranks[parameter.failOn]}, 0][0]
	_shown: [for s in ["CRITICAL", "HIGH", "MEDIUM", "LOW", "UNKNOWN"] if _ranks[s] >= _least {s}]

	// One line per report with anything at the least severity shown: the counts, the image, and the first three IDs,
	// worst first.
	_lines: [
		for k, reports in {vulns: _vulns, secrets: _secrets} for u, c in _controllers for r in reports[u]
		let N = *r.metadata.labels["trivy-operator.container.name"] | ""
		let Counts = [for s in _shown let n = *r.report.summary[_counts[s]] | 0 if n > 0 {"\(n) \(s)"}]
		let Items = [if k == "secrets" {*r.report.secrets | []}, *r.report.vulnerabilities | []][0]
		let Worst = list.SortStable([for i in Items if _ranks[i.severity] != _|_ if _ranks[i.severity] >= _least {i}], {
			x:    {...}
			y:    {...}
			less: _ranks[x.severity] > _ranks[y.severity]
		})
		let IDs = [for i in Worst {[if k == "secrets" {i.ruleID}, i.vulnerabilityID][0]}]
		let Total = list.Sum([for s in _shown {*r.report.summary[_counts[s]] | 0}])
		let What = [if k == "vulns" {""}, if Total == 1 {" secret"}, " secrets"][0]
		let Seen = [if len(IDs) > 0 {" (\(strings.Join(list.Take(IDs, 3), ", ")))"}, ""][0]
		if len(Counts) > 0 {
			"\(c.target.where): \(strings.Join(Counts, ", "))\(What) in \(*c.images[N] | N)\(Seen)"
		},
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
		if len(_timedOut) > 0 {fail: "\(strings.Join(_timedOut, "; ")): raise the addon's scanJobTimeout, or scan a large image with its scanMode filesystem"},
		if len(_missing) > 0 {
			let Failed = [if len(_failed) > 0 {"; \(strings.Join(_failed, "; ")): trivy-operator's logs name the reason"}, ""][0]
			wait: "waiting for trivy to scan \(strings.Join([for m in _missing {m.text}], "; "))\(Failed)"
		},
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
