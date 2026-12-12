import "vela/test"

// The step ahead of the charts that keeps one log tailer per cluster.
_check: {
	definition: "../definitions/alloy-vector-check"
	parameter: collect: *"all" | string
}

_read: {
	_returns: {...}
	out: "vela/kube": "#Read": [{$params: value: {kind: "Application", metadata: {name: "addon-vector", namespace: "vela-system"}}, $returns: _returns}]
}

"no vector addon: Alloy tails the pod logs": test.#WorkflowStepExec & _check & {
	mocks: (_read & {_returns: err: "applications.core.oam.dev \"addon-vector\" not found"}).out
	expect: {phase: "succeeded", message: "No vector addon: Alloy collects pod logs (logs.collect=all)"}
}

"refuses log collection beside the vector addon, naming logs.collect=off": test.#WorkflowStepExec & _check & {
	mocks: (_read & {_returns: value: {apiVersion: "core.oam.dev/v1beta1", kind: "Application", metadata: {name: "addon-vector", namespace: "vela-system"}}}).out
	expect: {
		phase:   "failed"
		message: =~"^the vector addon is enabled, and its agents collect pod logs: one log tailer per cluster, so enable alloy with logs.collect=off"
	}
}

"refuses selected too": test.#WorkflowStepExec & _check & {
	parameter: collect: "selected"
	mocks: (_read & {_returns: value: {kind: "Application", metadata: name: "addon-vector"}}).out
	expect: {phase: "failed", message: =~"logs.collect=off"}
}

"a read that fails for another reason fails, saying why": test.#WorkflowStepExec & _check & {
	mocks: (_read & {_returns: err: "applications.core.oam.dev is forbidden"}).out
	expect: {phase: "failed", message: "can't read vela-system/addon-vector, to check for the vector addon: applications.core.oam.dev is forbidden"}
}
