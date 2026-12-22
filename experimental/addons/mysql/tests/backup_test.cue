import (
	"crypto/sha256"
	"encoding/hex"
	"strings"
	"vela/test"
)

_b: {
	definition: "mysql/v1alpha1/backup"
	crds: ["crds/mysql.yaml"]
	context: namespace: "mysql"
	parameter: cluster: "shop-db"
}

// A backup is named for the cluster and a hash of the step's session.
_name: "shop-db-\(strings.SliceRunes(hex.Encode(sha256.Sum256("mysql/shop-db/test-step-id")), 0, 10))"

// What the operator reports on the backup, for the mocked runs.
_reports: {
	_status: {...}
	mocks: "vela/kube": "#Apply": {$params: value: kind: "PerconaServerMySQLBackup", $returns: value: status: _status}
}

"makes a full backup to the cluster's bucket, whose data outlives the object, and waits for it": test.#WorkflowStepExec & _b & {
	expect: {
		phase:   "running"
		message: "Backup of shop-db: Waiting to start as \(_name)"
		resources: [{
			apiVersion: "ps.percona.com/v1"
			kind:       "PerconaServerMySQLBackup"
			metadata: {name: _name, namespace: "mysql", finalizers?: _|_}
			spec: {clusterName: "shop-db", storageName: "main", type: "full", startingDeadlineSeconds: 3600} @exact()
		}]
	}
}

"another namespace, and less patience": test.#WorkflowStepExec & _b & {
	parameter: {namespace: "payments", timeout: "10m"}
	resources: [{apiVersion: "v1", kind: "Namespace", metadata: name: "payments"}]
	expect: resources: [{
		apiVersion: "ps.percona.com/v1"
		kind:       "PerconaServerMySQLBackup"
		metadata: {name: "shop-db-\(strings.SliceRunes(hex.Encode(sha256.Sum256("payments/shop-db/test-step-id")), 0, 10))", namespace: "payments"}
		spec: startingDeadlineSeconds: 600
	}]
}

"waits while the backup runs": test.#WorkflowStepExec & _b & (_reports & {_status: state: "Running"}) & {
	expect: {phase: "running", message: "Backup of shop-db: Running as \(_name)"}
}

"waits out a cluster that stops being ready": test.#WorkflowStepExec & _b & (_reports & {_status: {state: "Suspended", stateDescription: "cluster is initializing"}}) & {
	expect: {phase: "running", message: "Backup of shop-db: Suspended as \(_name): cluster is initializing"}
}

"succeeds once stored, naming the backup and where it went": test.#WorkflowStepExec & _b & (_reports & {_status: {state: "Succeeded", destination: "s3://shop-backups/shop-db-2026-12-22-02:00:00-full"}}) & {
	expect: {phase: "succeeded", message: "Backup of shop-db stored as \(_name) at s3://shop-backups/shop-db-2026-12-22-02:00:00-full"}
}

"fails with why the backup couldn't start": test.#WorkflowStepExec & _b & (_reports & {_status: {state: "Error", stateDescription: "backup did not start before startingDeadlineSeconds expired"}}) & {
	expect: {phase: "failed", message: "Backup of shop-db failed: backup did not start before startingDeadlineSeconds expired"}
}

"fails on a cluster with no bucket, saying where to set one": test.#WorkflowStepExec & _b & (_reports & {_status: {state: "Error", stateDescription: "main not found in spec.backup.storages in PerconaServerMySQL CustomResource"}}) & {
	expect: {phase: "failed", message: "shop-db has no bucket to back up to: set backup.s3 on its cluster component first"}
}

"fails when the backup fails part way, saying where to look": test.#WorkflowStepExec & _b & (_reports & {_status: state: "Failed"}) & {
	expect: {phase: "failed", message: "Backup of shop-db failed: see kubectl -n mysql describe ps-backup \(_name)"}
}

"fails when the backup can't be made": test.#WorkflowStepExec & _b & {
	mocks: "vela/kube": "#Apply": {$params: value: kind: "PerconaServerMySQLBackup", $returns: err: "forbidden"}
	expect: {phase: "failed", message: "can't make PerconaServerMySQLBackup mysql/\(_name): forbidden"}
}

"refuses a timeout with no unit": test.#WorkflowStepExec & _b & {
	parameter: timeout: "60"
	expect: phase:      "failed"
}
