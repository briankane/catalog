import (
	"crypto/sha256"
	"encoding/hex"
	"strings"
	"vela/test"
)

_r: {
	definition: "mysql/v1alpha1/restore"
	crds: ["crds/mysql.yaml"]
	context: namespace: "mysql"
}

_name: "shop-db-\(strings.SliceRunes(hex.Encode(sha256.Sum256("mysql/shop-db/test-step-id")), 0, 10))"
_s3: {bucket: "shop-backups", region: "us-east-1", credentialsSecret: "shop-backup-s3"}

// The cluster to restore, with its bucket.
_db: {
	apiVersion: "ps.percona.com/v1"
	kind:       "PerconaServerMySQL"
	metadata: {name: "shop-db", namespace: "mysql"}
	spec: backup: storages: main: {type: "s3", s3: _s3, verifyTLS: true}
}
_ok: {parameter: {cluster: "shop-db", from: *"nightly-1" | string, confirm: "shop-db"}, resources: [_db, ...]}

// A restore an earlier pass of the step made, as the operator reports it.
_made: {
	_status: {...}
	out: {
		apiVersion: "ps.percona.com/v1"
		kind:       "PerconaServerMySQLRestore"
		metadata: {name: _name, namespace: "mysql"}
		spec: {clusterName: "shop-db", backupName: "nightly-1"}
		status: _status
	}
}

// The operator's record of the cluster's users, which a restore clears.
_record: {apiVersion: "v1", kind: "Secret", metadata: {name: "shop-db-internal-custom-users", namespace: "mysql"}, stringData: shop: "test-only"}

// What the restore is left as once it has finished: with no backup in it, the operator refuses one made again from it.
_disarmed: calls: "vela/kube": "#Apply": [{$params: value: {metadata: annotations: {"mysql.oam.dev/restored-from": "nightly-1"}, spec: {clusterName: "shop-db"} @exact()}}] @exact()

"restores a backup by name, in place, and waits": test.#WorkflowStepExec & _r & _ok & {
	expect: {
		phase:   "running"
		message: "Restore of shop-db from nightly-1: Waiting to start"
		resources: [{
			apiVersion: "ps.percona.com/v1"
			kind:       "PerconaServerMySQLRestore"
			metadata: {name: _name, namespace: "mysql"}
			spec: {clusterName: "shop-db", backupName: "nightly-1"} @exact()
		}]
	}
}

"restores from where a backup is stored, through the cluster's own bucket and keys": test.#WorkflowStepExec & _r & _ok & {
	parameter: from: "s3://shop-backups/shop-db-2026-12-22-02:00:00-full"
	expect: {
		phase: "running"
		resources: [{
			apiVersion: "ps.percona.com/v1"
			kind:       "PerconaServerMySQLRestore"
			metadata: {name: _name, namespace: "mysql"}
			spec: {clusterName: "shop-db", backupSource: {destination: "s3://shop-backups/shop-db-2026-12-22-02:00:00-full", storage: {type: "s3", s3: _s3, verifyTLS: true}}} @exact()
		}]
	}
}

"refuses without the cluster's name in confirm, and makes nothing": test.#WorkflowStepExec & _r & {
	parameter: {cluster: "shop-db", from: "nightly-1", confirm: "yes"}
	resources: [_db]
	expect: {
		phase:   "failed"
		message: "confirm is yes, not shop-db: a restore stops the cluster and drops everything written since the backup, so confirm must repeat its name. Nothing was changed"
		calls: "vela/kube"?: "#Apply"?: _|_
	}
}

"refuses a cluster that doesn't exist": test.#WorkflowStepExec & _r & {
	parameter: {cluster: "shop-db", from: "nightly-1", confirm: "shop-db"}
	expect: {phase: "failed", message: =~"^can't read PerconaServerMySQL mysql/shop-db: .*not found", calls: "vela/kube": "#Apply"?: _|_}
}

"refuses a cluster with no bucket": test.#WorkflowStepExec & _r & {
	parameter: {cluster: "shop-db", from: "nightly-1", confirm: "shop-db"}
	resources: [{apiVersion: "ps.percona.com/v1", kind: "PerconaServerMySQL", metadata: {name: "shop-db", namespace: "mysql"}, spec: backup: enabled: true}]
	expect: {phase: "failed", message: "shop-db has no bucket to restore from: set backup.s3 on its cluster component first", calls: "vela/kube": "#Apply"?: _|_}
}

"refuses a backup in a bucket the cluster doesn't read": test.#WorkflowStepExec & _r & _ok & {
	parameter: from: "s3://other/shop-db-2026-12-22-02:00:00-full"
	expect: {phase: "failed", message: =~"is in bucket other, and shop-db reads backups from shop-backups", calls: "vela/kube": "#Apply"?: _|_}
}

"waits while it runs, saying what the operator says": test.#WorkflowStepExec & _r & _ok & {
	resources: [_db, (_made & {_status: {state: "Running", stateDescription: "Waiting for cluster to become ready after restore"}}).out]
	expect: {phase: "running", message: "Restore of shop-db from nightly-1: Running: Waiting for cluster to become ready after restore"}
	expect: calls: "vela/kube": "#Apply": [{$params: value: spec: backupName: "nightly-1"}] @exact()
	expect: calls: "vela/kube": "#Delete"?: _|_
}

"succeeds once the cluster serves again": test.#WorkflowStepExec & _r & _ok & {
	resources: [_db, (_made & {_status: {state: "Succeeded"}}).out, _record]
	expect: {phase: "succeeded", message: "shop-db is back to nightly-1"}
	expect: _disarmed
	expect: calls: "vela/kube": "#Delete": [
		{$params: {
			value: {apiVersion: "v1", kind: "Pod", metadata: namespace: "mysql"}
			filter: {namespace: "mysql", matchingLabels: {"app.kubernetes.io/instance": _name, "app.kubernetes.io/part-of": "percona-server-restore"}} @exact()
		}},
		{$params: value: {apiVersion: "v1", kind: "Secret", metadata: {name: "shop-db-internal-custom-users", namespace: "mysql"}}},
	] @exact()
}

"succeeds, saying what still holds the volume, when it can't delete the restore's pods": test.#WorkflowStepExec & _r & _ok & {
	resources: [_db, (_made & {_status: state: "Succeeded"}).out, _record]
	mocks: "vela/kube": "#Delete": {$params: value: kind: "Pod", $returns: err: "forbidden"}
	expect: {phase: "succeeded", message: "shop-db is back to nightly-1. The restore's finished pods hold its first volume, and couldn't be deleted: forbidden"}
}

"succeeds with no record to clear, as for a cluster with no users": test.#WorkflowStepExec & _r & _ok & {
	resources: [_db, (_made & {_status: state: "Succeeded"}).out]
	expect: phase: "succeeded"
}

"says what to delete when it can't have the users made again": test.#WorkflowStepExec & _r & _ok & {
	resources: [_db, (_made & {_status: state: "Succeeded"}).out]
	mocks: "vela/kube": "#Delete": {$params: value: kind: "Secret", $returns: err: "forbidden"}
	expect: {phase: "failed", message: "shop-db is back to nightly-1, but its users may have the passwords they had then. Delete Secret mysql/shop-db-internal-custom-users to put that right: forbidden"}
}

"fails before anything is stopped, saying so": test.#WorkflowStepExec & _r & _ok & {
	resources: [_db, (_made & {_status: {state: "Error", stateDescription: "PerconaServerMySQLBackup nightly-1 in namespace mysql is not found"}}).out]
	expect: {phase: "failed", message: "Restore of shop-db from nightly-1 refused, and nothing was changed: PerconaServerMySQLBackup nightly-1 in namespace mysql is not found"}
	expect: _disarmed
}

"fails with the cluster stopped, saying so and where to look": test.#WorkflowStepExec & _r & _ok & {
	resources: [_db, (_made & {_status: {state: "Failed"}}).out]
	expect: {phase: "failed", message: "Restore of shop-db from nightly-1 failed, and the cluster is still stopped. See the logs of its Job: kubectl -n mysql logs job/xb-restore-\(_name)"}
	expect: calls: "vela/kube": "#Delete"?: _|_
	expect: _disarmed
}

"fails when the restore can't be made": test.#WorkflowStepExec & _r & _ok & {
	mocks: "vela/kube": "#Apply": {$params: value: kind: "PerconaServerMySQLRestore", $returns: err: "forbidden"}
	expect: {phase: "failed", message: "can't make PerconaServerMySQLRestore mysql/\(_name): forbidden"}
}

"a finished restore from the bucket is left without its backup too": test.#WorkflowStepExec & _r & _ok & {
	parameter: from: "s3://shop-backups/shop-db-2026-12-22-02:00:00-full"
	resources: [_db, (_made & {_status: state: "Succeeded"}).out]
	expect: {
		phase: "succeeded"
		calls: "vela/kube": "#Apply": [{$params: value: {metadata: annotations: "mysql.oam.dev/restored-from": "s3://shop-backups/shop-db-2026-12-22-02:00:00-full", spec: {clusterName: "shop-db"} @exact()}}] @exact()
	}
}
