// This file sorts first on purpose: vela def test's render cases leak the kinds they output into client-go's global
// scheme, and a step case applying one of those kinds afterwards fails in the apply's strategic merge.
import "vela/test"

_step: {
	definition: "flink/v1alpha1/snapshot"
	crds: ["crds/flinkstatesnapshots.yaml"]
	context: {appName: "fraud", namespace: "streaming"}
}

// _snapshot is the FlinkStateSnapshot a run of the step asks for, as the operator reports it.
_snapshot: {
	_state: *"" | string
	_error: *"" | string
	out: {
		apiVersion: "flink.apache.org/v1beta1"
		kind:       "FlinkStateSnapshot"
		metadata: name: "fraud-detector-test-step-id"
		spec: {
			jobReference: {kind: "FlinkDeployment", name: "fraud-detector"}
			savepoint: {disposeOnDelete: false, alreadyExists: false}
			backoffLimit: 0
		}
		if _state != "" {
			status: {
				state: _state
				if _error != "" {error: _error}
				if _state == "COMPLETED" {path: "s3://flink/savepoints/savepoint-8f3c2a-0123456789ab"}
			}
		}
	}
}

"asks for a savepoint of the deployment and waits for it": test.#WorkflowStepExec & _step & {
	parameter: deployment: "fraud-detector"
	expect: {
		phase:   "running"
		message: "Waiting for savepoint fraud-detector-test-step-id of fraud-detector: TRIGGER_PENDING"
		resources: [{
			apiVersion: "flink.apache.org/v1beta1"
			kind:       "FlinkStateSnapshot"
			metadata: {name: "fraud-detector-test-step-id", namespace: "streaming"}
			spec: {
				jobReference: {kind: "FlinkDeployment", name: "fraud-detector"} @exact()
				savepoint: {disposeOnDelete: false, alreadyExists: false} @exact()
				backoffLimit: 0
				checkpoint?:  _|_
			} @exact()
		}]
	}
}

"keeps waiting while it is taken": test.#WorkflowStepExec & _step & {
	parameter: deployment: "fraud-detector"
	resources: [(_snapshot & {_state: "IN_PROGRESS"}).out]
	expect: {
		phase:   "running"
		message: "Waiting for savepoint fraud-detector-test-step-id of fraud-detector: IN_PROGRESS"
	}
}

"succeeds once complete": test.#WorkflowStepExec & _step & {
	parameter: deployment: "fraud-detector"
	resources: [(_snapshot & {_state: "COMPLETED"}).out]
	expect: phase: "succeeded"
}

"fails with the operator's error": test.#WorkflowStepExec & _step & {
	parameter: deployment: "fraud-detector"
	resources: [(_snapshot & {_state: "FAILED", _error: "Job 8f3c2a is not running"}).out]
	expect: {
		phase:   "failed"
		message: =~"Savepoint fraud-detector-test-step-id of fraud-detector FAILED: Job 8f3c2a is not running"
	}
}

"fails when abandoned": test.#WorkflowStepExec & _step & {
	parameter: deployment: "fraud-detector"
	resources: [(_snapshot & {_state: "ABANDONED"}).out]
	expect: {
		phase:   "failed"
		message: =~"Savepoint fraud-detector-test-step-id of fraud-detector ABANDONED"
	}
}

"a checkpoint of a session job, in another namespace": test.#WorkflowStepExec & _step & {
	parameter: {deployment: "top-speed", kind: "FlinkSessionJob", type: "checkpoint", namespace: "analytics"}
	resources: [{apiVersion: "v1", kind: "ConfigMap", metadata: {name: "marker", namespace: "analytics"}}]
	expect: resources: [{
		apiVersion: "flink.apache.org/v1beta1"
		kind:       "FlinkStateSnapshot"
		metadata: {name: "top-speed-test-step-id", namespace: "analytics"}
		spec: {
			jobReference: {kind: "FlinkSessionJob", name: "top-speed"}
			checkpoint: {}
			savepoint?: _|_
		}
	}]
}

"a savepoint to a path, in a format, removed with the snapshot": test.#WorkflowStepExec & _step & {
	parameter: {deployment: "fraud-detector", path: "s3://flink/savepoints/before-upgrade", formatType: "NATIVE", disposeOnDelete: true, backoffLimit: 2}
	expect: resources: [{
		apiVersion: "flink.apache.org/v1beta1"
		kind:       "FlinkStateSnapshot"
		metadata: {name: "fraud-detector-test-step-id", namespace: "streaming"}
		spec: {
			savepoint: {path: "s3://flink/savepoints/before-upgrade", formatType: "NATIVE", disposeOnDelete: true, alreadyExists: false} @exact()
			backoffLimit: 2
		}
	}]
}
