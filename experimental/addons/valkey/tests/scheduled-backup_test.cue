import "vela/test"

_t: {
	definition: "valkey/v1alpha1/scheduled-backup"
	context: {name: "cache", appName: "shop", namespace: "valkey", componentType: "valkey-v1alpha1-cluster"}
	workload: {apiVersion: "hyperspike.io/v1", kind: "Valkey", metadata: name: "cache"}
}

"backs up the cluster every night to a bucket, keeping 7, the keys from a Secret by name": test.#TraitRender & _t & {
	parameter: {schedule: "0 3 * * *", bucket: "valkey-backups", endpoint: "seaweedfs-s3.seaweedfs:8333", insecure: true, credentials: secret: "backup-keys"}
	expect: outputs: "scheduled-backup": {
		apiVersion: "hyperspike.io/v1"
		kind:       "ValkeyScheduledBackup"
		metadata: name: "cache-backup"
		spec: {
			schedule: "0 3 * * *"
			keep:     7
			suspend:  false
			template: {
				valkeyName: "cache"
				destination: s3: {bucket: "valkey-backups", endpoint: "seaweedfs-s3.seaweedfs:8333", insecure: true, credentialsSecret: {name: "backup-keys"} @exact()} @exact()
			} @exact()
		} @exact()
	}
}

"region, prefix, keep, suspend and a service account": test.#TraitRender & _t & {
	parameter: {schedule: "@daily", bucket: "valkey-backups", region: "eu-west-1", prefix: "shop", keep: 30, suspend: true, serviceAccount: "valkey-backup"}
	expect: outputs: "scheduled-backup": spec: {
		keep:    30
		suspend: true
		template: {
			destination: s3: {bucket: "valkey-backups", region: "eu-west-1", prefix: "shop", insecure: false} @exact()
			serviceAccountName: "valkey-backup"
		}
	}
}

"refuses a schedule that isn't cron": test.#TraitRender & _t & {
	parameter: {schedule: "every night", bucket: "valkey-backups"}
	expect: error: _
}

"refuses keeping none": test.#TraitRender & _t & {
	parameter: {schedule: "@daily", bucket: "valkey-backups", keep: 0}
	expect: error: _
}

"refuses an endpoint with a scheme, which the operator adds": test.#TraitRender & _t & {
	parameter: {schedule: "@daily", bucket: "valkey-backups", endpoint: "https://s3.example.com"}
	expect: error: _
}

// --- status ---

"healthy with the last backup and the next": test.#TraitStatus & _t & {
	parameter: {schedule: "@daily", bucket: "valkey-backups"}
	observed: outputs: "scheduled-backup": status: {lastBackup: "cache-backup-29453760", nextScheduleTime: "2026-12-20T00:00:00Z"}
	expect: {
		healthy: true
		message: "Last backup cache-backup-29453760; next at 2026-12-20T00:00:00Z"
		details: {lastBackup: "cache-backup-29453760", nextBackup: "2026-12-20T00:00:00Z"}
	}
}

"healthy before the first backup, saying when": test.#TraitStatus & _t & {
	parameter: {schedule: "@daily", bucket: "valkey-backups"}
	observed: outputs: "scheduled-backup": status: {}
	expect: {healthy: true, message: "Backing up on @daily; none taken yet"}
}

"unhealthy when the operator refuses the schedule": test.#TraitStatus & _t & {
	parameter: {schedule: "61 * * * *", bucket: "valkey-backups"}
	observed: outputs: "scheduled-backup": status: conditions: [{type: "Ready", status: "False", reason: "InvalidSchedule", message: "invalid schedule: minute 61 out of range"}]
	expect: {healthy: false, message: "Schedule refused: invalid schedule: minute 61 out of range"}
}
