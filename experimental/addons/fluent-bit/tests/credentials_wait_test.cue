import "vela/test"

// The step that holds the outputs with credentials until their Secret has every key they name.
_wait: {
	definition: "../definitions/fluent-bit-credentials-wait"
	parameter: {namespace: "fluent", secret: "fluent-bit-output-credentials", keys: ["datadog-api-key", "loki-password"]}
}

_read: {
	_returns: {...}
	out: "vela/kube": "#Read": [{$params: value: {kind: "Secret", metadata: {name: "fluent-bit-output-credentials", namespace: "fluent"}}, $returns: _returns}]
}

"goes ahead once the Secret has every key": test.#WorkflowStepExec & _wait & {
	mocks: (_read & {_returns: value: data: {"datadog-api-key": "ZGQ=", "loki-password": "bGs=", other: "eA=="}}).out
	expect: {phase: "succeeded", message: "fluent/fluent-bit-output-credentials has every key the outputs name"}
}

"waits for a missing Secret, naming it and how to make it": test.#WorkflowStepExec & _wait & {
	mocks: (_read & {_returns: err: "secrets \"fluent-bit-output-credentials\" not found"}).out
	expect: {
		phase:   "running"
		message: "waiting for the Secret fluent/fluent-bit-output-credentials, with keys datadog-api-key, loki-password: the outputs that name credentials start once it has them. Make it with kubectl create secret generic -n fluent, or as a fluent-bit-output-credentials Config distributed there"
	}
}

"waits for the keys still missing, naming only those": test.#WorkflowStepExec & _wait & {
	mocks: (_read & {_returns: value: data: "datadog-api-key": "ZGQ="}).out
	expect: {phase: "running", message: "waiting for key loki-password in the Secret fluent/fluent-bit-output-credentials: the outputs that name credentials start once it has them"}
}

"a read that fails for another reason fails, saying why": test.#WorkflowStepExec & _wait & {
	mocks: (_read & {_returns: err: "secrets is forbidden"}).out
	expect: {phase: "failed", message: "can't read fluent/fluent-bit-output-credentials: secrets is forbidden"}
}
