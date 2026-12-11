import (
	"crypto/sha256"
	"encoding/hex"
	"strings"
	"vela/builtin"
	"vela/kube"
)

analysis: {
	type:        "workflow-step"
	alias:       "Run an analysis"
	description: "Runs an Argo Rollouts AnalysisTemplate once as an AnalysisRun, and passes the step only if it does: a gate on metrics between environments, with no Rollout needed."
}

template: {
	_ns: *parameter.namespace | context.namespace
	_on: {if parameter.cluster != _|_ {cluster: parameter.cluster}}
	_kind: [if parameter.clusterScoped {"ClusterAnalysisTemplate"}, "AnalysisTemplate"][0]
	_tname: "\(_kind) \(parameter.template)"

	source: kube.#Read & {
		$params: _on & {value: {
			apiVersion: "argoproj.io/v1alpha1"
			kind:       _kind
			metadata: {
				name: parameter.template
				if !parameter.clusterScoped {namespace: _ns}
			}
		}}
	}
	_tFound: source.$returns.err == _|_
	_t: *source.$returns.value.spec | {}

	// One AnalysisRun per run of the step: its name carries the step's session.
	_short: strings.SliceRunes(parameter.template, 0, [if len(parameter.template) > 40 {40}, len(parameter.template)][0])
	_runName: "\(_short)-\(strings.SliceRunes(hex.Encode(sha256.Sum256("\(_ns)/\(parameter.template)/\(context.stepSessionID)")), 0, 10))"

	run: kube.#Read & {
		$params: _on & {value: {
			apiVersion: "argoproj.io/v1alpha1"
			kind:       "AnalysisRun"
			metadata: {name: _runName, namespace: _ns}
		}}
	}
	_runFound: run.$returns.err == _|_
	_rs: *run.$returns.value.status | {}

	// The step's arguments over the template's own.
	_given: {for a in *parameter.args | [] {(a.name): a}}
	_args: [for a in *_t.args | [] {
		name: a.name
		if _given[a.name] != _|_ if _given[a.name].value != _|_ {value: _given[a.name].value}
		if _given[a.name] != _|_ if _given[a.name].secret != _|_ {valueFrom: secretKeyRef: _given[a.name].secret}
		if _given[a.name] == _|_ if a.value != _|_ {value: a.value}
		if _given[a.name] == _|_ if a.valueFrom != _|_ {valueFrom: a.valueFrom}
	}]
	_missing: [for a in _args if a.value == _|_ && a.valueFrom == _|_ {a.name}]

	_metrics: *_t.metrics | []
	_count: {for m in _metrics {(m.name): *m.count | 0}}
	_results: [for r in *_rs.metricResults | [] {
		_of: [if (*_count[r.name] | 0) > 0 {"/\(_count[r.name])"}, ""][0]
		measured:     "\(r.name) \(*r.count | 0)\(_of) measured"
		successful:   "\(r.name) \(*r.successful | 0)\(_of) successful"
		inconclusive: "\(r.name) \(*r.inconclusive | 0)\(_of) inconclusive"
		failed: [if r.message != _|_ {"\(r.name): \(r.message)"}, "\(r.name) \(*r.failed | 0)\(_of) failed"][0]
	}]
	_phase: *_rs.phase | ""

	_start: _tFound && !_runFound && len(_missing) == 0 && len(_both) == 0
	if _start {apply: kube.#Apply & {$params: _on & {value: {
		apiVersion: "argoproj.io/v1alpha1"
		kind:       "AnalysisRun"
		metadata: {
			name:      _runName
			namespace: _ns
			labels: "rollouts.oam.dev/template": parameter.template
		}
		spec: {
			metrics: _metrics
			if len(_args) > 0 {args: _args}
		}
	}}}}

	_both: [for a in *parameter.args | [] if a.value != _|_ && a.secret != _|_ {a.name}]

	_outcome: [
		if len(_both) > 0 {fail: "args \(strings.Join(_both, ", ")): give a value or a secret, not both"},
		if !_tFound {wait: "Waiting for \(_tname)\([if !parameter.clusterScoped {" in \(_ns)"}, ""][0])"},
		if !_runFound && len(_missing) > 0 {fail: "\(_tname) needs a value for its argument \(strings.Join(_missing, ", "))"},
		if _start {wait: "Running analysis \(_runName): \(strings.Join([for m in _metrics {m.name}], ", "))"},
		if _phase == "Successful" {done: "Analysis \(_runName) passed: \(strings.Join([for r in _results {r.successful}], ", "))"},
		if _phase == "Failed" || _phase == "Error" {fail: "Analysis \(_runName) failed: \(*_rs.message | strings.Join([for r in _results {r.failed}], "; "))"},
		if _phase == "Inconclusive" {fail: "Analysis \(_runName) was inconclusive: \(strings.Join([for r in _results {r.inconclusive}], ", "))"},
		if len(_results) > 0 {wait: "Running analysis \(_runName): \(strings.Join([for r in _results {r.measured}], ", "))"},
		{wait: "Running analysis \(_runName): \(strings.Join([for m in _metrics {m.name}], ", "))"},
	][0]

	if _outcome.fail != _|_ {
		failed: builtin.#Fail & {$params: message: _outcome.fail}
	}
	wait: builtin.#ConditionalWait & {
		$params: {
			continue: _outcome.done != _|_
			if _outcome.wait != _|_ {message: _outcome.wait}
		}
	}
	if _outcome.done != _|_ {
		done: builtin.#Message & {$params: message: _outcome.done}
	}

	parameter: {
		// +usage=The AnalysisTemplate to run, such as an argo-rollouts/v1alpha1/analysis-template component's
		// +ui:label=Template
		// +ui:placeholder=success-rate
		template: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
		// +usage=A ClusterAnalysisTemplate rather than one in the namespace
		// +ui:label=Cluster Scoped
		clusterScoped: *false | bool
		// +usage=Values for the template's arguments, over any it gives itself
		// +ui:label=Arguments
		// +ui:rowKey=name
		args?: [...close({
			// +usage=The argument's name, as the template declares it
			// +ui:label=Name
			name: string & !=""
			// +usage=Its value
			// +ui:label=Value
			value?: string
			// +usage=Its value from a key of a Secret in the namespace, for a token
			// +ui:label=From Secret
			secret?: {
				// +ui:label=Secret
				// +ui:optionsFrom=secrets
				name: string & !=""
				// +ui:label=Key
				key: string & !=""
			}
		})]
		// +usage=The namespace to run it in, and the AnalysisTemplate's. Default: the Application's
		// +ui:advanced
		// +ui:label=Namespace
		namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The cluster to run it on, where Argo Rollouts runs and the metrics are reachable. Default: the hub
		// +ui:advanced
		// +ui:label=Cluster
		// +ui:optionsFrom=clusters
		cluster?: string
	}
}
