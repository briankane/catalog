import "vela/test"

_ready: {
	definition: "../definitions/falco-ready"
	crds: ["crds/falcos.yaml"]
	context: namespace: "vela-system"
	parameter: {namespace: "falco", policies: []}
}

// _falco is the Falco the addon writes, as the operator reports on it: each condition carries the generation it saw,
// and the status none of its own.
_falco: {
	_conditions: [...{...}]
	_observed: *1 | int
	out: {
		apiVersion: "instance.falcosecurity.dev/v1alpha1"
		kind:       "Falco"
		metadata: {name: "falco", namespace: "falco"}
		spec: {}
		status: {conditions: [for c in _conditions {c & {observedGeneration: _observed}}], version: "0.45.2"}
	}
}

"succeeds once Falco is available": test.#WorkflowStepExec & _ready & {
	resources: [(_falco & {_conditions: [{type: "Reconciled", status: "True"}, {type: "Available", status: "True", reason: "DaemonSetAvailable", message: "DaemonSet is available"}]}).out]
	expect: {phase: "succeeded", message: "Falco 0.45.2 is up"}
}

"waits while the DaemonSet comes up, with the operator's message": test.#WorkflowStepExec & _ready & {
	resources: [(_falco & {_conditions: [{type: "Available", status: "False", reason: "DaemonSetUnavailable", message: "0 of 1 pods available"}]}).out]
	expect: {phase: "running", message: "Falco falco/falco isn't available yet: 0 of 1 pods available"}
}

"waits while Available is for an older generation": test.#WorkflowStepExec & _ready & {
	resources: [(_falco & {_observed: 0, _conditions: [{type: "Available", status: "True", reason: "DaemonSetAvailable", message: "DaemonSet is available"}]}).out]
	expect: {phase: "running", message: "Waiting for the Falco Operator to take up the latest change to Falco falco/falco"}
}

"waits before the operator reports": test.#WorkflowStepExec & _ready & {
	resources: [(_falco & {_conditions: []}).out]
	expect: {phase: "running", message: "Waiting for the Falco Operator to report on Falco falco/falco"}
}

"waits for the Falco to be written": test.#WorkflowStepExec & _ready & {
	expect: {phase: "running", message: "Waiting for the Falco Operator to report on Falco falco/falco"}
}
