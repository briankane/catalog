// Sorts first: vela def test's render cases leak the kinds they output into client-go's global scheme, and a step case
// applying one afterwards can fail in the apply's strategic merge.
import "vela/test"

_restore: {
	definition: "seaweedfs/v1alpha1/restore"
	crds: ["crds/seaweedrestores.yaml"]
	context: {appName: "shop", namespace: "shop"}
}

// _load is the SeaweedRestore the step makes, as the operator reports it.
_load: {
	_phase: string
	_conditions: [...{type: string, status: string, message: *"" | string}]
	out: {
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "SeaweedRestore"
		metadata: {name: "files-restore-test-step-id", namespace: "shop"}
		spec: {clusterName: "files", backupName: "nightly-1", filerPath: "/"}
		status: {
			phase: _phase
			conditions: [for c in _conditions {c & {reason: "R", lastTransitionTime: "2026-12-10T10:00:00Z"}}]
		}
	}
}

"restores a backup by name into the store, and waits for the operator": test.#WorkflowStepExec & _restore & {
	parameter: {cluster: "files", from: backup: "nightly-1"}
	expect: {
		phase:   "running"
		message: "Waiting for the SeaweedFS operator to start restore files-restore-test-step-id"
		resources: [{
			apiVersion: "seaweed.seaweedfs.com/v1"
			kind:       "SeaweedRestore"
			metadata: {name: "files-restore-test-step-id", namespace: "shop"}
			spec: {clusterName: "files", backupName: "nightly-1", filerPath: "/", backupSource?: _|_}
		}]
	}
}

"restores a snapshot by its place in a storage": test.#WorkflowStepExec & _restore & {
	parameter: {cluster: "files", from: snapshot: {storage: "offsite", path: "files/nightly-1/filer.meta.gz"}, filerPath: "/buckets", name: "recover"}
	expect: resources: [{
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "SeaweedRestore"
		metadata: name: "recover"
		spec: {clusterName: "files", backupSource: {storageName: "offsite", metaPath: "files/nightly-1/filer.meta.gz"}, filerPath: "/buckets", backupName?: _|_}
	}]
}

"says why while the snapshot can't be found": test.#WorkflowStepExec & _restore & {
	parameter: {cluster: "files", from: backup: "nightly-1"}
	resources: [(_load & {_phase: "Pending", _conditions: [{type: "SourceResolved", status: "False", message: "SeaweedBackup nightly-1 not found"}]}).out]
	expect: {phase: "running", message: "Waiting for restore files-restore-test-step-id to find its snapshot: SeaweedBackup nightly-1 not found"}
}

"keeps waiting while the restore runs": test.#WorkflowStepExec & _restore & {
	parameter: {cluster: "files", from: backup: "nightly-1"}
	resources: [(_load & {_phase: "Running", _conditions: [{type: "SourceResolved", status: "True"}]}).out]
	expect: {phase: "running", message: "Waiting for restore files-restore-test-step-id into files: Running"}
}

"succeeds once the restore is complete": test.#WorkflowStepExec & _restore & {
	parameter: {cluster: "files", from: backup: "nightly-1"}
	resources: [(_load & {_phase: "Completed", _conditions: [{type: "Complete", status: "True"}]}).out]
	expect: phase: "succeeded"
}

"fails with the operator's reason when the restore fails": test.#WorkflowStepExec & _restore & {
	parameter: {cluster: "files", from: backup: "nightly-1"}
	resources: [(_load & {_phase: "Failed", _conditions: [{type: "Complete", status: "False", message: "job failed: BackoffLimitExceeded"}]}).out]
	expect: {phase: "failed", message: "Restore files-restore-test-step-id into files failed: job failed: BackoffLimitExceeded"}
}

"fails on both a backup and a snapshot, which the operator refuses together": test.#WorkflowStepExec & _restore & {
	parameter: {cluster: "files", from: {backup: "nightly-1", snapshot: {storage: "offsite", path: "x"}}}
	expect: {phase: "failed", message: "Restore from exactly one of a backup or a snapshot"}
}

"fails with neither a backup nor a snapshot": test.#WorkflowStepExec & _restore & {
	parameter: {cluster: "files", from: {}}
	expect: {phase: "failed", message: "Restore from exactly one of a backup or a snapshot"}
}
