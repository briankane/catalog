import (
	"list"
	"strings"
	"vela/kube"
)

vulnerabilities: {
	type:        "source"
	alias:       "Trivy Vulnerabilities"
	description: "The latest Trivy Operator scan of another Application's component: counts per severity, exposed secrets, and each container's image by digest, so a component can deploy only an image that scanned clean. Reads the hub's reports."
}

template: {
	schema: {
		scanned:  int
		critical: int
		high:     int
		medium:   int
		low:      int
		unknown:  int
		secrets:  int
		images: [...{
			container:  string
			image:      string
			repository: string
			digest:     string
		}]
		clean:   bool
		updated: string
	}

	// A scan changes at most once a rescan interval; a read that fails keeps the last answer, so a production
	// Application reading staging stays on what it had.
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
		// +usage=The namespace the component's Pods run in. Default: the reading Application's own
		// +ui:label=Namespace
		namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Refuse the source while the component has vulnerabilities or exposed secrets at or above this severity, so whatever reads it keeps its last clean answer. Default: refuse nothing, and give clean as no CRITICAL finding
		// +ui:label=Fail On
		failOn?: "CRITICAL" | "HIGH" | "MEDIUM" | "LOW"
	}

	_ns: *parameter.namespace | context.namespace
	_what: "\(_ns)/\(parameter.app) component \(parameter.component)"

	#list: {
		_kind: string
		_labels?: {...}
		kube.#List & {
			$params: {
				resource: {
					apiVersion: [if _kind == "Pod" {"v1"}, "aquasecurity.github.io/v1alpha1"][0]
					kind:       _kind
				}
				filter: {
					namespace: _ns
					if _labels != _|_ {matchingLabels: _labels}
				}
			}
		}
	}
	_pods: #list & {_kind: "Pod", _labels: {"app.oam.dev/name": parameter.app, "app.oam.dev/component": parameter.component}}
	_vulnerabilityReports: #list & {_kind: "VulnerabilityReport"}
	_secretReports: #list & {_kind: "ExposedSecretReport"}

	// Each Pod's controller, which trivy scans and owns the reports, or the Pod itself where it has none.
	_controllers: {
		for p in *_pods.$returns.items | []
		let O = [for o in *p.metadata.ownerReferences | [] if (*o.controller | false) {o}, {kind: "Pod", name: p.metadata.name, uid: *p.metadata.uid | p.metadata.name}][0] {
			(O.uid): {
				uid:  O.uid
				kind: O.kind
				name: O.name
				containers: [for c in p.spec.containers {c.name}]
				images: {for c in p.spec.containers {(c.name): c.image}}
			}
		}
	}
	_scannedKinds: ["ReplicaSet", "StatefulSet", "DaemonSet", "ReplicationController", "Pod"]
	#owned: {
		_uid: string
		_items: [...]
		out: [for r in _items for o in *r.metadata.ownerReferences | [] if o.uid == _uid {r}]
	}
	_vulns: [for u, ctl in _controllers for rep in (#owned & {_uid: u, _items: *_vulnerabilityReports.$returns.items | []}).out {c: ctl, r: rep}]
	_secrets: [for u, ctl in _controllers for rep in (#owned & {_uid: u, _items: *_secretReports.$returns.items | []}).out {c: ctl, r: rep}]
	_missing: [
		for u, c in _controllers if list.Contains(_scannedKinds, c.kind) for n in c.containers
		if len([for v in _vulns if v.c.uid == u if (*v.r.metadata.labels["trivy-operator.container.name"] | "") == n {v}]) == 0 {
			"\(c.kind) \(c.name), container \(n)"
		},
	]

	_ranks: {UNKNOWN: 0, LOW: 1, MEDIUM: 2, HIGH: 3, CRITICAL: 4}
	_counts: {CRITICAL: "criticalCount", HIGH: "highCount", MEDIUM: "mediumCount", LOW: "lowCount", UNKNOWN: "unknownCount"}
	_least: [if parameter.failOn != _|_ {_ranks[parameter.failOn]}, _ranks.CRITICAL][0]
	_atLeast: [for s in ["CRITICAL", "HIGH", "MEDIUM", "LOW", "UNKNOWN"] if _ranks[s] >= _least {s}]
	#sum: {
		_items: [...]
		_s: string
		out: list.Sum([for i in _items {*i.r.report.summary[_counts[_s]] | 0}])
	}

	// #found is what one report holds at or above the least severity, as text, if anything.
	#found: {
		_v: {...}
		_secret: bool
		let N = *_v.r.metadata.labels["trivy-operator.container.name"] | ""
		let Counts = [for s in _atLeast let n = *_v.r.report.summary[_counts[s]] | 0 if n > 0 {"\(n) \(s)"}]
		let Total = list.Sum([for s in _atLeast {*_v.r.report.summary[_counts[s]] | 0}])
		let What = [if !_secret {""}, if Total == 1 {" secret"}, " secrets"][0]
		out: [if len(Counts) > 0 {"\(strings.Join(Counts, ", "))\(What), at or above \(*parameter.failOn | "CRITICAL"), in \(*_v.c.images[N] | N)"}]
	}
	_found: [
		for v in _vulns for f in (#found & {_v: v, _secret: false}).out {f},
		for v in _secrets for f in (#found & {_v: v, _secret: true}).out {f},
	]

	errs: [
		if _pods.$returns != _|_ if len(_controllers) == 0 {"\(_what) has no Pods"},
		if len(_controllers) > 0 if len(_missing) > 0 {"trivy hasn't scanned \(_what) yet: \(strings.Join(_missing, "; "))"},
		if parameter.failOn != _|_ if len(_missing) == 0 for f in _found {"\(_what) has \(f)"},
	]

	output: {
		scanned: len(_vulns)
		for s in ["CRITICAL", "HIGH", "MEDIUM", "LOW", "UNKNOWN"] {
			(strings.ToLower(s)): (#sum & {_items: _vulns, _s: s}).out
		}
		secrets: list.Sum([for s in ["CRITICAL", "HIGH", "MEDIUM", "LOW"] {(#sum & {_items: _secrets, _s: s}).out}])
		images: [for v in _vulns {
			let N = *v.r.metadata.labels["trivy-operator.container.name"] | ""
			container:  N
			image:      *v.c.images[N] | ""
			repository: strings.TrimPrefix("\(*v.r.report.registry.server | "")/\(v.r.report.artifact.repository)", "/")
			digest:     *v.r.report.artifact.digest | ""
		}]
		clean: len(_found) == 0
		updated: [for t in list.Sort([for v in _vulns {v.r.report.updateTimestamp}], list.Descending) {t}, ""][0]
	}
}
