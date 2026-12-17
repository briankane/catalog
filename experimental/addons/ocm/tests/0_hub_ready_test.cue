import "vela/test"

_ready: definition: "../definitions/ocm-hub-ready"

// _manager answers the step's read of the ClusterManager with these conditions.
_manager: {
	_conditions: [...{...}]
	_err: *"" | string
	out: "vela/kube": "#Read": [{
		$params: value: kind: "ClusterManager"
		$returns: [if _err != "" {err: _err}, {value: {metadata: name: "cluster-manager", status: conditions: _conditions}}][0]
	}]
}

"waits while the hub's controllers and webhooks roll out": test.#WorkflowStepExec & _ready & {
	mocks: (_manager & {_conditions: [{type: "Applied", status: "True"}, {type: "Progressing", status: "True"}]}).out
	expect: {phase: "running", message: "Waiting for the OCM hub's controllers and webhooks to roll out"}
}

"waits for a ClusterManager not yet applied": test.#WorkflowStepExec & _ready & {
	mocks: (_manager & {_conditions: []}).out
	expect: phase: "running"
}

"waits while the ClusterManager isn't there yet": test.#WorkflowStepExec & _ready & {
	mocks: (_manager & {_err: "clustermanagers.operator.open-cluster-management.io \"cluster-manager\" not found"}).out
	expect: phase: "running"
}

"goes on once applied and rolled out": test.#WorkflowStepExec & _ready & {
	mocks: (_manager & {_conditions: [{type: "Applied", status: "True"}, {type: "Progressing", status: "False"}]}).out
	expect: phase: "succeeded"
}
