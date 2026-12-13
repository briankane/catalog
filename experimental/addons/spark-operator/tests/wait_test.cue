import "vela/test"

_wait: {
	definition: "spark/v1alpha1/wait"
	crds: ["crds/spark.yaml"]
	context: namespace: "batch"
}

// _run is the SparkApplication etl in the state given.
_run: {
	_state: string
	_extra: {...}
	out: {
		apiVersion: "sparkoperator.k8s.io/v1beta2"
		kind:       "SparkApplication"
		metadata: {name: "etl", namespace: "batch"}
		spec: {type: "Scala", sparkVersion: "4.2.1", mainApplicationFile: "local:///x.jar", driver: {}, executor: {}}
		status: {applicationState: state: _state} & _extra
	}
}

"succeeds once the run completes, with its id and end time as outputs": test.#WorkflowStepExec & _wait & {
	parameter: application: "etl"
	resources: [(_run & {_state: "COMPLETED", _extra: {sparkApplicationId: "spark-1a2b", terminationTime: "2026-12-13T10:05:12Z"}}).out]
	expect: {
		phase: "succeeded"
		calls: "vela/kube": "#Read": [{$params: value: {apiVersion: "sparkoperator.k8s.io/v1beta2", kind: "SparkApplication", metadata: {name: "etl", namespace: "batch"}}}]
	}
}

"fails the step once the run fails, with Spark's message": test.#WorkflowStepExec & _wait & {
	parameter: application: "etl"
	resources: [(_run & {_state: "FAILED", _extra: applicationState: errorMessage: "driver container failed with ExitCode: 1, Reason: Error"}).out]
	expect: {phase: "failed", message: =~"SparkApplication etl failed: driver container failed with ExitCode: 1, Reason: Error"}
}

"fails the step when the run can't be submitted": test.#WorkflowStepExec & _wait & {
	parameter: application: "etl"
	resources: [(_run & {_state: "SUBMISSION_FAILED", _extra: applicationState: errorMessage: "serviceaccounts \"spark\" not found"}).out]
	expect: {phase: "failed", message: =~"SparkApplication etl couldn't be submitted: serviceaccounts \"spark\" not found"}
}

"waits while it runs, with its executors": test.#WorkflowStepExec & _wait & {
	parameter: application: "etl"
	resources: [(_run & {_state: "RUNNING", _extra: executorState: {"etl-exec-1": "RUNNING", "etl-exec-2": "RUNNING"}}).out]
	expect: {phase: "running", message: "Waiting for SparkApplication etl to complete: running, 2 executors"}
}

"waits while the driver starts its executors, without counting none": test.#WorkflowStepExec & _wait & {
	parameter: application: "etl"
	resources: [(_run & {_state: "RUNNING"}).out]
	expect: {phase: "running", message: "Waiting for SparkApplication etl to complete: running, starting executors"}
}

"waits while it is suspended in a queue": test.#WorkflowStepExec & _wait & {
	parameter: application: "etl"
	resources: [(_run & {_state: "SUSPENDED"}).out]
	expect: {phase: "running", message: "Waiting for SparkApplication etl to complete: suspended, waiting in a queue"}
}

"waits while it fails, as a retry may follow": test.#WorkflowStepExec & _wait & {
	parameter: application: "etl"
	resources: [(_run & {_state: "FAILING"}).out]
	expect: {phase: "running", message: "Waiting for SparkApplication etl to complete: failing, a retry may follow"}
}

"waits before the operator picks it up": test.#WorkflowStepExec & _wait & {
	parameter: application: "etl"
	resources: [(_run & {_state: ""}).out]
	expect: {phase: "running", message: "Waiting for SparkApplication etl to complete: not submitted yet"}
}

"waits for a SparkApplication that doesn't exist yet": test.#WorkflowStepExec & _wait & {
	parameter: application: "etl"
	expect: {phase: "running", message: "Waiting for SparkApplication etl in batch"}
}

"reads the SparkApplication in another namespace": test.#WorkflowStepExec & _wait & {
	parameter: {application: "etl", namespace: "data"}
	expect: {
		phase: "running"
		calls: "vela/kube": "#Read": [{$params: value: metadata: {name: "etl", namespace: "data"}}]
	}
}

"reads the SparkApplication on the cluster named": test.#WorkflowStepExec & _wait & {
	parameter: {application: "etl", cluster: "batch-west"}
	mocks: "vela/kube": "#Read": {$returns: err: "not found"}
	expect: calls: "vela/kube": "#Read": [{$params: cluster: "batch-west"}]
}
