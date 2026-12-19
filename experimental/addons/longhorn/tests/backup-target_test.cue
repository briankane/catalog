import "vela/test"

_bt: {
	definition: "longhorn/v1alpha1/backup-target"
	context: {name: *"offsite" | string, appName: "storage", namespace: *"vela-system" | string, appNamespace: *"vela-system" | string}
}

"renders an S3 target in longhorn-system, its credentials by Secret name": test.#ComponentRender & _bt & {
	parameter: {url: "s3://backups@us-east-1/longhorn", credentialSecret: "longhorn-offsite-credentials"}
	expect: output: {
		apiVersion: "longhorn.io/v1beta2"
		kind:       "BackupTarget"
		metadata: {name: "offsite", namespace: "longhorn-system"}
		spec: {backupTargetURL: "s3://backups@us-east-1/longhorn", credentialSecret: "longhorn-offsite-credentials", pollInterval: "5m"} @exact()
	}
}

"renders an NFS target with no credentials, polled hourly": test.#ComponentRender & _bt & {
	parameter: {url: "nfs://backup.example.com:/exports/longhorn", pollInterval: "1h"}
	expect: output: spec: {backupTargetURL: "nfs://backup.example.com:/exports/longhorn", credentialSecret: "", pollInterval: "1h"}
}

"refuses a URL Longhorn can't use": test.#ComponentRender & _bt & {
	parameter: url: "https://backups.example.com"
	expect: error: _
}

"refuses an Application outside vela-system": test.#ComponentRender & _bt & {
	context: {namespace: "shop", appNamespace: "shop"}
	parameter: url: "s3://backups@us-east-1/longhorn"
	expect: error: =~"only an Application in vela-system makes one"
}

"refuses the name default, the addon's own target": test.#ComponentRender & _bt & {
	context: name: "default"
	parameter: url: "s3://backups@us-east-1/longhorn"
	expect: error: =~"default is the addon's own backup target"
}

"healthy once Longhorn reaches it": test.#ComponentStatus & _bt & {
	parameter: url: "s3://backups@us-east-1/longhorn"
	observed: output: status: {available: true, lastSyncedAt: "2026-12-19T10:00:00Z"}
	expect: {
		healthy: true
		message: "Available: s3://backups@us-east-1/longhorn"
		details: {url: "s3://backups@us-east-1/longhorn", available: "true", lastSynced: "2026-12-19T10:00:00Z"}
	}
}

"unavailable with Longhorn's reason": test.#ComponentStatus & _bt & {
	parameter: url: "s3://backups@us-east-1/longhorn"
	observed: output: status: {available: false, conditions: [{type: "Unavailable", status: "True", reason: "Unavailable", message: "failed to list backup volumes: AccessDenied"}]}
	expect: {healthy: false, message: "Unavailable: failed to list backup volumes: AccessDenied"}
}

"waiting before Longhorn reports": test.#ComponentStatus & _bt & {
	parameter: url: "s3://backups@us-east-1/longhorn"
	observed: output: {}
	expect: {healthy: false, message: "Waiting for Longhorn to reach s3://backups@us-east-1/longhorn"}
}
