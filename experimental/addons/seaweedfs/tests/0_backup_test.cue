// Sorts first: vela def test's render cases leak the kinds they output into client-go's global scheme, and a step case
// applying one afterwards can fail in the apply's strategic merge.
import "vela/test"

_backup: {
	definition: "seaweedfs/v1alpha1/backup"
	crds: ["crds/seaweedbackups.yaml"]
	context: {appName: "shop", namespace: "shop"}
}

// _snap is the SeaweedBackup the step makes, as the operator reports it.
_snap: {
	_name:  *"files-test-step-id" | string
	_phase: string
	_complete?: {status: string, message?: string}
	out: {
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "SeaweedBackup"
		metadata: {name: _name, namespace: "shop"}
		spec: {clusterName: "files", storageName: "offsite", filerPath: "/", reclaimPolicy: "Retain"}
		status: {
			phase: _phase
			if _phase == "Completed" {destination: "s3://snapshots/files/files-test-step-id/filer.meta.gz"}
			if _complete != _|_ {conditions: [{type: "Complete", reason: "Done", message: *"" | string, lastTransitionTime: "2026-12-10T10:00:00Z"} & _complete]}
		}
	}
}

"makes a SeaweedBackup named for the run, and waits for the operator": test.#WorkflowStepExec & _backup & {
	parameter: {cluster: "files", storage: "offsite"}
	expect: {
		phase:   "running"
		message: "Waiting for the SeaweedFS operator to start backup files-test-step-id"
		resources: [{
			apiVersion: "seaweed.seaweedfs.com/v1"
			kind:       "SeaweedBackup"
			metadata: {name: "files-test-step-id", namespace: "shop"}
			spec: {clusterName: "files", storageName: "offsite", filerPath: "/", reclaimPolicy: "Retain"}
		}]
	}
}

"names the backup, its path and reclaim policy as asked": test.#WorkflowStepExec & _backup & {
	parameter: {cluster: "files", storage: "local", filerPath: "/buckets", reclaimPolicy: "Delete", name: "before-upgrade"}
	expect: resources: [{
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "SeaweedBackup"
		metadata: name: "before-upgrade"
		spec: {storageName: "local", filerPath: "/buckets", reclaimPolicy: "Delete"}
	}]
}

"keeps waiting while the snapshot runs": test.#WorkflowStepExec & _backup & {
	parameter: {cluster: "files", storage: "offsite"}
	resources: [(_snap & {_phase: "Running"}).out]
	expect: {phase: "running", message: "Waiting for backup files-test-step-id of files: Running"}
}

"succeeds once the snapshot is complete, saying where it went": test.#WorkflowStepExec & _backup & {
	parameter: {cluster: "files", storage: "offsite"}
	resources: [(_snap & {_phase: "Completed", _complete: status: "True"}).out]
	expect: {phase: "succeeded", message: "Backed up to s3://snapshots/files/files-test-step-id/filer.meta.gz"}
}

"fails with the operator's reason when the snapshot fails": test.#WorkflowStepExec & _backup & {
	parameter: {cluster: "files", storage: "offsite"}
	resources: [(_snap & {_phase: "Failed", _complete: {status: "False", message: "job failed: BackoffLimitExceeded"}}).out]
	expect: {phase: "failed", message: "Backup files-test-step-id of files failed: job failed: BackoffLimitExceeded"}
}

"fails on a reclaim policy the operator doesn't know": test.#WorkflowStepExec & _backup & {
	parameter: {cluster: "files", storage: "offsite", reclaimPolicy: "Keep"}
	expect: {phase: "failed", message: =~"parameter.reclaimPolicy"}
}

"fails on a path not from the filer's root": test.#WorkflowStepExec & _backup & {
	parameter: {cluster: "files", storage: "offsite", filerPath: "buckets"}
	expect: {phase: "failed", message: =~"parameter.filerPath"}
}
