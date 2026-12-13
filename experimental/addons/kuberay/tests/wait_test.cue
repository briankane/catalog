import "vela/test"

_wait: {
	definition: "kuberay/v1alpha1/wait"
	crds: ["crds/kuberay.yaml"]
	context: namespace: "ml"
}

// _rayJob is the RayJob pi with the status given.
_rayJob: {
	_status: {...}
	out: {
		apiVersion: "ray.io/v1"
		kind:       "RayJob"
		metadata: {name: "pi", namespace: "ml"}
		spec: entrypoint: "python pi.py"
		status: _status
	}
}

"succeeds once the job is complete, with its id, message and dashboard as outputs": test.#WorkflowStepExec & _wait & {
	parameter: name: "pi"
	resources: [(_rayJob & {_status: {jobDeploymentStatus: "Complete", jobStatus: "SUCCEEDED", jobId: "pi-8hx2n", message: "Job finished successfully.", dashboardURL: "pi-x7k2p-head-svc.ml.svc.cluster.local:8265"}}).out]
	expect: {
		phase:   "succeeded"
		message: "RayJob pi succeeded: job pi-8hx2n"
		calls: "vela/kube": "#Read": [{$params: value: {apiVersion: "ray.io/v1", kind: "RayJob", metadata: {name: "pi", namespace: "ml"}}}]
	}
}

"fails the step once the job fails, with Ray's reason": test.#WorkflowStepExec & _wait & {
	parameter: name: "pi"
	resources: [(_rayJob & {_status: {jobDeploymentStatus: "Failed", jobStatus: "FAILED", reason: "AppFailed", message: "Job entrypoint command failed with exit code 1"}}).out]
	expect: {phase: "failed", message: =~"RayJob pi failed: AppFailed: Job entrypoint command failed with exit code 1"}
}

"fails the step when KubeRay refuses the spec": test.#WorkflowStepExec & _wait & {
	parameter: name: "pi"
	resources: [(_rayJob & {_status: {jobDeploymentStatus: "ValidationFailed", reason: "ValidationFailed", message: "The RayJob spec is invalid"}}).out]
	expect: {phase: "failed", message: =~"RayJob pi failed: ValidationFailed: The RayJob spec is invalid"}
}

"fails the step when a complete job was stopped rather than succeeding": test.#WorkflowStepExec & _wait & {
	parameter: name: "pi"
	resources: [(_rayJob & {_status: {jobDeploymentStatus: "Complete", jobStatus: "STOPPED"}}).out]
	expect: {phase: "failed", message: =~"RayJob pi ended STOPPED"}
}

"waits while it runs, with Ray's job status": test.#WorkflowStepExec & _wait & {
	parameter: name: "pi"
	resources: [(_rayJob & {_status: {jobDeploymentStatus: "Running", jobStatus: "RUNNING"}}).out]
	expect: {phase: "running", message: "Waiting for RayJob pi to finish: job RUNNING"}
}

"waits while its cluster starts": test.#WorkflowStepExec & _wait & {
	parameter: name: "pi"
	resources: [(_rayJob & {_status: jobDeploymentStatus: "Initializing"}).out]
	expect: {phase: "running", message: "Waiting for RayJob pi to finish: starting its cluster"}
}

"waits while it is suspended in a queue": test.#WorkflowStepExec & _wait & {
	parameter: name: "pi"
	resources: [(_rayJob & {_status: jobDeploymentStatus: "Suspended"}).out]
	expect: {phase: "running", message: "Waiting for RayJob pi to finish: suspended, waiting in a queue?"}
}

"waits for a RayJob that doesn't exist yet": test.#WorkflowStepExec & _wait & {
	parameter: name: "pi"
	expect: {phase: "running", message: "Waiting for RayJob pi in ml"}
}

"reads the RayJob in another namespace": test.#WorkflowStepExec & _wait & {
	parameter: {name: "pi", namespace: "research"}
	expect: {
		phase: "running"
		calls: "vela/kube": "#Read": [{$params: value: metadata: {name: "pi", namespace: "research"}}]
	}
}

"reads the RayJob on the cluster named": test.#WorkflowStepExec & _wait & {
	parameter: {name: "pi", cluster: "gpu"}
	mocks: "vela/kube": "#Read": {$returns: err: "not found"}
	expect: calls: "vela/kube": "#Read": [{$params: cluster: "gpu"}]
}

"leaves out the logs KubeRay appends to a failed job's message": test.#WorkflowStepExec & _wait & {
	parameter: name: "pi"
	resources: [(_rayJob & {_status: {jobDeploymentStatus: "Failed", reason: "AppFailed", message: "Job entrypoint command failed with exit code 3, last available logs (truncated to 20,000 chars):\nRunning entrypoint for job pi-fgff8"}}).out]
	expect: {phase: "failed", message: "RayJob pi failed: AppFailed: Job entrypoint command failed with exit code 3; its logs are in the dashboard or the submitter Job's pod"}
}

"keeps the first line of a message Ray writes over many": test.#WorkflowStepExec & _wait & {
	parameter: name: "pi"
	resources: [(_rayJob & {_status: {jobDeploymentStatus: "Failed", reason: "AppFailed", message: "Unexpected error occurred: 1 worker(s) were killed due to the node running low on memory\nOOM kill reason: Memory usage exceeded threshold"}}).out]
	expect: {phase: "failed", message: "RayJob pi failed: AppFailed: Unexpected error occurred: 1 worker(s) were killed due to the node running low on memory; more in the dashboard"}
}
