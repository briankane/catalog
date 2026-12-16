import (
	"vela/builtin"
	"vela/kube"
)

"fluent-bit-tailer-check": {
	type: "workflow-step"
	labels: "custom.definition.oam.dev/ui-hidden": "true"
	description: "Refuses the fluent-bit addon while the vector or alloy addon tails pod logs, so each cluster has one log tailer."
}
template: {
	// Each addon's Application on the hub, with the step of its own that refuses it beside the other tailer. That step runs
	// only while the addon goes on to tail pod logs, and succeeds only where it does, so a succeeded one means it tails
	// them: vector's alloy-check off its datadog-agent source, alloy's vector-check with logs.collect at all or selected.
	_tailers: [{
		addon: "vector"
		step:  "alloy-check"
		off:   "set the vector addon's source to datadog-agent first, or disable it"
	}, {
		addon: "alloy"
		step:  "vector-check"
		off:   "set the alloy addon's logs.collect=off first, which keeps its events, traces, profiles and metrics"
	}]
	reads: {
		for t in _tailers {
			(t.addon): kube.#Read & {$params: value: {
				apiVersion: "core.oam.dev/v1beta1"
				kind:       "Application"
				metadata: {name: "addon-\(t.addon)", namespace: "vela-system"}
			}}
		}
	}
	_found: [for t in _tailers {
		let R = reads[t.addon].$returns
		let Err = [if R != _|_ if R.err != _|_ {R.err}, ""][0]
		let Steps = [if R != _|_ if Err == "" if R.value.status != _|_ if R.value.status.workflow != _|_ if R.value.status.workflow.steps != _|_ {R.value.status.workflow.steps}, []][0]
		addon: t.addon
		off:   t.off
		read:  R != _|_
		err: [if Err =~ "not found" {""}, Err][0]
		tails: len([for s in Steps if s.name == t.step if s.phase != _|_ if s.phase == "succeeded" {s}]) > 0
	}]
	_read: len([for f in _found if f.read {f}]) == len(_tailers)
	_failed: [for f in _found if f.err != "" {"can't read vela-system/addon-\(f.addon), to check for the \(f.addon) addon: \(f.err)"}]
	_tailing: [for f in _found if f.err == "" if f.tails {"the \(f.addon) addon is enabled and tails pod logs: one log tailer per cluster, so \(f.off)"}]

	if _read {
		if len(_failed) > 0 {
			fail: builtin.#Fail & {$params: message: _failed[0]}
		}
		if len(_failed) == 0 && len(_tailing) > 0 {
			fail: builtin.#Fail & {$params: message: _tailing[0]}
		}
		if len(_failed) == 0 && len(_tailing) == 0 {
			message: builtin.#Message & {$params: message: "No vector or alloy addon tailing pod logs: Fluent Bit collects them"}
		}
	}
}
