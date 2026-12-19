import (
	"crypto/sha256"
	"encoding/hex"
	"strings"
	"vela/test"
)

_b: {
	definition: "valkey/v1alpha1/backup"
	crds: ["crds/valkey.yaml"]
	context: namespace: "valkey"
}

// A backup is named for the cluster and a hash of the step's session.
_name: "cache-\(strings.SliceRunes(hex.Encode(sha256.Sum256("valkey/cache/test-step-id")), 0, 10))"

// What the operator reports on the backup, for the mocked runs.
_reports: {
	_status: {...}
	mocks: "vela/kube": "#Apply": {$params: value: kind: "ValkeyBackup", $returns: value: status: _status}
}

"makes a ValkeyBackup of the cluster to the bucket, the keys from a Secret by name, and waits for it": test.#WorkflowStepExec & _b & {
	parameter: {cluster: "cache", bucket: "valkey-backups", endpoint: "seaweedfs-s3.seaweedfs:8333", insecure: true, credentials: secret: "backup-keys"}
	expect: {
		phase:   "running"
		message: "Backup of cache: Pending as ValkeyBackup \(_name)"
		resources: [{
			apiVersion: "hyperspike.io/v1"
			kind:       "ValkeyBackup"
			metadata: {name: _name, namespace: "valkey"}
			spec: {
				valkeyName: "cache"
				destination: s3: {bucket: "valkey-backups", endpoint: "seaweedfs-s3.seaweedfs:8333", insecure: true, credentialsSecret: {name: "backup-keys"} @exact()} @exact()
			} @exact()
		}]
	}
}

"region, prefix, a service account and another namespace": test.#WorkflowStepExec & _b & {
	parameter: {cluster: "cache", bucket: "valkey-backups", region: "eu-west-1", prefix: "shop", serviceAccount: "valkey-backup", namespace: "payments"}
	resources: [{apiVersion: "v1", kind: "Namespace", metadata: name: "payments"}]
	expect: resources: [{
		apiVersion: "hyperspike.io/v1"
		kind:       "ValkeyBackup"
		metadata: {name: "cache-\(strings.SliceRunes(hex.Encode(sha256.Sum256("payments/cache/test-step-id")), 0, 10))", namespace: "payments"}
		spec: {
			destination: s3: {bucket: "valkey-backups", region: "eu-west-1", prefix: "shop", insecure: false} @exact()
			serviceAccountName: "valkey-backup"
		}
	}]
}

"waits while the backup runs, saying what the operator says": test.#WorkflowStepExec & _b & (_reports & {_status: conditions: [{type: "Succeeded", status: "False", reason: "Running", message: "backing up 1 shard"}]}) & {
	parameter: {cluster: "cache", bucket: "valkey-backups"}
	expect: {phase: "running", message: "Backup of cache: Running as ValkeyBackup \(_name): backing up 1 shard"}
}

"succeeds once stored, naming the backup and where it went": test.#WorkflowStepExec & _b & (_reports & {_status: {location: "s3://valkey-backups/valkey/\(_name)", conditions: [{type: "Succeeded", status: "True", reason: "Completed"}]}}) & {
	parameter: {cluster: "cache", bucket: "valkey-backups"}
	expect: {phase: "succeeded", message: "Backup of cache stored as ValkeyBackup \(_name) at s3://valkey-backups/valkey/\(_name)"}
}

"fails with why the backup failed": test.#WorkflowStepExec & _b & (_reports & {_status: conditions: [{type: "Succeeded", status: "False", reason: "Failed", message: "AccessDenied: the keys can't write to valkey-backups"}]}) & {
	parameter: {cluster: "cache", bucket: "valkey-backups"}
	expect: {phase: "failed", message: "Backup of cache failed: AccessDenied: the keys can't write to valkey-backups"}
}

"fails naming the backup when the operator says no more": test.#WorkflowStepExec & _b & (_reports & {_status: conditions: [{type: "Succeeded", status: "False", reason: "Failed"}]}) & {
	parameter: {cluster: "cache", bucket: "valkey-backups"}
	expect: {phase: "failed", message: "Backup of cache failed: see kubectl -n valkey describe valkeybackup \(_name)"}
}

"fails when the backup can't be made": test.#WorkflowStepExec & _b & {
	parameter: {cluster: "cache", bucket: "valkey-backups"}
	mocks: "vela/kube": "#Apply": {$params: value: kind: "ValkeyBackup", $returns: err: "admission webhook denied the request"}
	expect: {phase: "failed", message: "can't make ValkeyBackup valkey/\(_name): admission webhook denied the request"}
}

"refuses a bucket name S3 can't take": test.#WorkflowStepExec & _b & {
	parameter: {cluster: "cache", bucket: "Valkey_Backups"}
	expect: phase: "failed"
}
