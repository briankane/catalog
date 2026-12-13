import (
	"crypto/sha256"
	"encoding/hex"
	"list"
	"strings"
	"vela/builtin"
	"vela/kube"
)

"image-check": {
	type:        "workflow-step"
	alias:       "Trivy Image Check"
	description: "Has Trivy Operator scan images before anything runs them, then fails the workflow, or warns, when they have vulnerabilities or exposed secrets at or above a severity."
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

	_cluster: *parameter.cluster | ""
	_namespace: [if parameter.namespace != _|_ {parameter.namespace}, context.namespace][0]
	// One CronJob per Application and set of images, so a run that timed out finds its scan done next time.
	_name: "trivy-image-check-" + strings.SliceRunes(hex.Encode(sha256.Sum256("\(context.name)/" + strings.Join(parameter.images, ","))), 0, 10)
	_containers: {for i, im in parameter.images {"image-\(i)": im}}
	_appUID: *app.$returns.value.metadata.uid | ""

	// What trivy scans: a CronJob of the images, suspended so it never runs, which trivy scans from its spec. The
	// Application owns it, so it goes with the Application if the step stops before deleting it.
	target: kube.#Apply & {$params: {
		cluster: _cluster
		value: {
			apiVersion: "batch/v1"
			kind:       "CronJob"
			metadata: {
				name:      _name
				namespace: _namespace
				labels: "app.oam.dev/name": context.name
				if _appUID != "" {
					ownerReferences: [{apiVersion: "core.oam.dev/v1beta1", kind: "Application", name: context.name, uid: _appUID}]
				}
			}
			spec: {
				suspend:  true
				schedule: "0 0 1 1 *"
				jobTemplate: spec: template: spec: {
					restartPolicy: "Never"
					containers: [for n, im in _containers {name: n, image: im}]
					if parameter.imagePullSecrets != _|_ {imagePullSecrets: [for s in parameter.imagePullSecrets {name: s}]}
				}
			}
		}
	}}
	_uid: *target.$returns.value.metadata.uid | ""

	vulnerabilityReports: kube.#List & {$params: {
		cluster: _cluster
		resource: {apiVersion: "aquasecurity.github.io/v1alpha1", kind: "VulnerabilityReport"}
		filter: {namespace: _namespace, matchingLabels: "trivy-operator.resource.kind": "CronJob"}
	}}
	secretReports: {
		if parameter.secrets {
			do: kube.#List & {$params: {
				cluster: _cluster
				resource: {apiVersion: "aquasecurity.github.io/v1alpha1", kind: "ExposedSecretReport"}
				filter: {namespace: _namespace, matchingLabels: "trivy-operator.resource.kind": "CronJob"}
			}}
		}
	}

	// The CronJob's reports, by their owner reference, keyed by container.
	_vulns: {for r in *vulnerabilityReports.$returns.values.items | [] if _uid != "" if len([for o in *r.metadata.ownerReferences | [] if o.uid == _uid {o}]) > 0 {
		(*r.metadata.labels["trivy-operator.container.name"] | ""): r
	}}
	_secrets: {for r in *secretReports.do.$returns.values.items | [] if _uid != "" if len([for o in *r.metadata.ownerReferences | [] if o.uid == _uid {o}]) > 0 {
		(*r.metadata.labels["trivy-operator.container.name"] | ""): r
	}}
	_missing: [for n, im in _containers if _vulns[n] == _|_ {im}]

	// While a report is missing: trivy's settings, as filesystem mode never scans a CronJob, and the CronJob's scan
	// Job, to say when it timed out. The operator deletes a finished Job at once and names each attempt alike, so a
	// timeout shows on the Job itself or, while trivy runs it again, in the events on its name.
	scanning: {
		if len(_missing) > 0 {
			settings: kube.#List & {$params: {
				cluster: _cluster
				resource: {apiVersion: "v1", kind: "ConfigMap"}
				filter: matchingLabels: "app.kubernetes.io/name": "trivy-operator"
			}}
			jobs: kube.#List & {$params: {
				cluster: _cluster
				resource: {apiVersion: "batch/v1", kind: "Job"}
				filter: matchingLabels: {
					"app.kubernetes.io/managed-by":      "trivy-operator"
					"trivy-operator.resource.kind":      "CronJob"
					"trivy-operator.resource.name":      _name
					"trivy-operator.resource.namespace": _namespace
				}
			}}
		}
	}
	_filesystem: len([for c in *scanning.settings.$returns.values.items | []
		if c.metadata.name == "trivy-operator-trivy-config"
		if (*c.data["trivy.command"] | "") == "filesystem" {c}]) > 0
	_jobs: *scanning.jobs.$returns.values.items | []
	jobEvents: {
		if len(_jobs) > 0 {
			do: kube.#List & {$params: {
				cluster: _cluster
				resource: {apiVersion: "v1", kind: "Event"}
				filter: namespace: _jobs[0].metadata.namespace
			}}
		}
	}
	_timedOut: [for j in _jobs
		let Conditions = [for x in *j.status.conditions | [] if x.type == "Failed" if x.status == "True" if (*x.reason | "") == "DeadlineExceeded" {x}]
		let Events = [for e in *jobEvents.do.$returns.values.items | []
			if (*e.involvedObject.kind | "") == "Job" if (*e.involvedObject.name | "") == j.metadata.name
			if (*e.reason | "") == "DeadlineExceeded" {e}]
		let S = *j.spec.activeDeadlineSeconds | 0
		let D = [if S > 0 && rem(S, 3600) == 0 {"\(div(S, 3600))h"}, if S > 0 && rem(S, 60) == 0 {"\(div(S, 60))m"}, "\(S)s"][0]
		if len(Conditions)+len(Events) > 0 {
			"trivy's scan of \(strings.Join(parameter.images, ", ")) timed out after \(D) (Job \(j.metadata.name) in \(j.metadata.namespace))"
		},
	]

	_ranks: {UNKNOWN: 0, LOW: 1, MEDIUM: 2, HIGH: 3, CRITICAL: 4}
	_counts: {CRITICAL: "criticalCount", HIGH: "highCount", MEDIUM: "mediumCount", LOW: "lowCount", UNKNOWN: "unknownCount"}
	_least: [if parameter.failOn != "none" {_ranks[parameter.failOn]}, 0][0]
	_shown: [for s in ["CRITICAL", "HIGH", "MEDIUM", "LOW", "UNKNOWN"] if _ranks[s] >= _least {s}]

	// One line per report with anything at the least severity shown: the counts, the image, and the first three IDs,
	// worst first.
	_lines: [
		for k, reports in {vulns: _vulns, secrets: _secrets} for n, r in reports if _containers[n] != _|_
		let Counts = [for s in _shown let c = *r.report.summary[_counts[s]] | 0 if c > 0 {"\(c) \(s)"}]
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
			"\(strings.Join(Counts, ", "))\(What) in \(_containers[n])\(Seen)"
		},
	]
	_over: parameter.failOn != "none" && len(_lines) > 0

	let Clean = [if parameter.failOn == "none" {"no findings"}, "no findings at \(parameter.failOn) or above"][0]
	// The step's result as text, for a notification step to send.
	message: [
		if len(_lines) > 0 {strings.Join(_lines, "; ")},
		"\(strings.Join(parameter.images, ", ")): \(Clean)",
	][0]

	// The counts behind the message, summed over every image.
	summary: {
		for s in ["CRITICAL", "HIGH", "MEDIUM", "LOW", "UNKNOWN"] {
			(strings.ToLower(s)): list.Sum([for _, r in _vulns {*r.report.summary[_counts[s]] | 0}])
		}
		secrets: list.Sum([for _, r in _secrets for s in ["CRITICAL", "HIGH", "MEDIUM", "LOW"] {*r.report.summary[_counts[s]] | 0}])
		images: parameter.images
	}

	let Outcome = [
		if len(_missing) > 0 if _filesystem {fail: "Trivy Operator scans in filesystem mode, which reads images from running Pods only, so it never scans an image before it runs: set the addon's scanMode to image to use this step"},
		if len(_missing) > 0 if len(_timedOut) > 0 {fail: "\(strings.Join(_timedOut, "; ")): raise the addon's scanJobTimeout"},
		if len(_missing) > 0 {wait: "waiting for trivy to scan \(strings.Join(_missing, ", "))"},
		if _over if parameter.onFindings == "fail" {fail: message},
		{done: message},
	][0]

	wait: {
		if Outcome.wait != _|_ {do: builtin.#ConditionalWait & {$params: {continue: false, message: Outcome.wait}}}
	}
	// Once the step has its answer, the CronJob goes, its reports with it, before the step fails or passes: the calls
	// run in the order they're written here. A delete that succeeds returns nothing, so the verdict can't wait on it.
	cleanup: {
		if Outcome.wait == _|_ {
			do: kube.#Delete & {$params: {
				cluster: _cluster
				value: {apiVersion: "batch/v1", kind: "CronJob", metadata: {name: _name, namespace: _namespace}}
			}}
		}
	}
	failed: {
		if Outcome.fail != _|_ {do: builtin.#Fail & {$params: message: Outcome.fail}}
	}
	done: {
		if Outcome.done != _|_ {do: builtin.#Message & {$params: message: Outcome.done}}
	}

	parameter: {
		// +usage=The images to scan, as a Pod names them, such as rayproject/ray:2.61.0
		// +ui:label=Images
		// +ui:placeholder=rayproject/ray:2.61.0
		images: [string, ...string]
		// +usage=The least severity that counts as a finding: one at or above it fails the step, or warns with onFindings warn. none reports the counts and never fails
		// +ui:label=Fail On
		failOn: *"CRITICAL" | "HIGH" | "MEDIUM" | "LOW" | "none"
		// +usage=Count the secrets trivy finds baked into the images, from its ExposedSecretReports, as well as their vulnerabilities
		// +ui:label=Exposed Secrets
		secrets: *true | bool
		// +usage=What a finding does: fail stops the workflow; warn lets it carry on, with the findings in the step's message
		// +ui:label=On Findings
		onFindings: *"fail" | "warn"
		// +usage=Secrets in the namespace holding the logins to pull private images with, as a Pod's imagePullSecrets
		// +ui:label=Image Pull Secrets
		imagePullSecrets?: [...string]
		// +usage=The namespace the scan runs in, one Trivy Operator watches. Default: the Application's
		// +ui:label=Namespace
		namespace?: string
		// +usage=The cluster whose Trivy Operator scans the images. Default: the hub
		// +ui:label=Cluster
		// +ui:optionsFrom=clusters
		cluster?: string
	}
}
