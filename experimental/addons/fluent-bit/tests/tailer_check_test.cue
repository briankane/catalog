import "vela/test"

// The step ahead of the deploy that keeps one log tailer per cluster, reading the vector and alloy addons' own checks.
_check: definition: "../definitions/fluent-bit-tailer-check"

// _reads mocks the two reads, vector's Application first.
_reads: {
	_vector: {...}
	_alloy: {...}
	out: "vela/kube": "#Read": [
		{$params: value: {kind: "Application", metadata: {name: "addon-vector", namespace: "vela-system"}}, $returns: _vector},
		{$params: value: {kind: "Application", metadata: {name: "addon-alloy", namespace: "vela-system"}}, $returns: _alloy},
	]
}

_missing: {
	_name: string
	out: err: "applications.core.oam.dev \"\(_name)\" not found"
}
_noVector: (_missing & {_name: "addon-vector"}).out
_noAlloy: (_missing & {_name: "addon-alloy"}).out

// _app is an addon's Application, its workflow having run steps.
_app: {
	_name: string
	_steps: [...{...}]
	out: value: {
		apiVersion: "core.oam.dev/v1beta1"
		kind:       "Application"
		metadata: {name: _name, namespace: "vela-system"}
		status: workflow: steps: _steps
	}
}

"neither vector nor alloy: Fluent Bit tails the pod logs": test.#WorkflowStepExec & _check & {
	mocks: (_reads & {_vector: _noVector, _alloy: _noAlloy}).out
	expect: {phase: "succeeded", message: "No vector or alloy addon tailing pod logs: Fluent Bit collects them"}
}

"refuses beside a vector addon whose agent tails pod logs, naming its datadog-agent source": test.#WorkflowStepExec & _check & {
	mocks: (_reads & {
		_vector: (_app & {_name: "addon-vector", _steps: [
			{name: "install-owners", phase: "succeeded"},
			{name: "alloy-check", type: "vector-alloy-check", phase: "succeeded"},
			{name: "deploy-deploy-vector", phase: "succeeded"},
		]}).out
		_alloy: _noAlloy
	}).out
	expect: {
		phase:   "failed"
		message: "the vector addon is enabled and tails pod logs: one log tailer per cluster, so set the vector addon's source to datadog-agent first, or disable it"
	}
}

"refuses beside an alloy addon that tails pod logs, naming logs.collect=off": test.#WorkflowStepExec & _check & {
	mocks: (_reads & {
		_vector: _noVector
		_alloy: (_app & {_name: "addon-alloy", _steps: [
			{name: "vector-check", type: "alloy-vector-check", phase: "succeeded"},
			{name: "deploy", phase: "succeeded"},
		]}).out
	}).out
	expect: {
		phase:   "failed"
		message: "the alloy addon is enabled and tails pod logs: one log tailer per cluster, so set the alloy addon's logs.collect=off first, which keeps its events, traces, profiles and metrics"
	}
}

"enables beside a vector addon on datadog-agent and an alloy addon with logs.collect=off, which run no check": test.#WorkflowStepExec & _check & {
	mocks: (_reads & {
		_vector: (_app & {_name: "addon-vector", _steps: [{name: "deploy-deploy-vector", phase: "succeeded"}]}).out
		_alloy: (_app & {_name: "addon-alloy", _steps: [{name: "deploy", phase: "succeeded"}]}).out
	}).out
	expect: {phase: "succeeded", message: "No vector or alloy addon tailing pod logs: Fluent Bit collects them"}
}

"a check that refused its own addon tails nothing": test.#WorkflowStepExec & _check & {
	mocks: (_reads & {
		_vector: (_app & {_name: "addon-vector", _steps: [{name: "alloy-check", phase: "failed"}]}).out
		_alloy: (_app & {_name: "addon-alloy", _steps: [{name: "vector-check", phase: "failed"}]}).out
	}).out
	expect: phase: "succeeded"
}

"a read that fails for another reason fails, saying why": test.#WorkflowStepExec & _check & {
	mocks: (_reads & {_vector: err: "applications.core.oam.dev is forbidden", _alloy: _noAlloy}).out
	expect: {phase: "failed", message: "can't read vela-system/addon-vector, to check for the vector addon: applications.core.oam.dev is forbidden"}
}
