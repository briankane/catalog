import "vela/test"

_rj: {
	definition: "longhorn/v1alpha1/recurring-job"
	context: {name: "nightly-backup", appName: "storage", namespace: *"vela-system" | string, appNamespace: *"vela-system" | string}
}

"renders a nightly backup keeping seven, in longhorn-system, in no group": test.#ComponentRender & _rj & {
	parameter: cron: "0 2 * * *"
	expect: output: {
		apiVersion: "longhorn.io/v1beta2"
		kind:       "RecurringJob"
		metadata: {name: "nightly-backup", namespace: "longhorn-system"}
		spec: {
			name:        "nightly-backup"
			task:        "backup"
			cron:        "0 2 * * *"
			retain:      7
			concurrency: 1
			groups: []
			labels: {}
		} @exact()
	}
}

"puts a snapshot job in groups, with labels, two at once": test.#ComponentRender & _rj & {
	parameter: {task: "snapshot", cron: "0 * * * *", retain: 24, concurrency: 2, groups: ["default", "critical"], labels: team: "shop"}
	expect: output: spec: {task: "snapshot", retain: 24, concurrency: 2, groups: ["default", "critical"], labels: {team: "shop"} @exact()}
}

"keeps backups by age on Longhorn 1.13": test.#ComponentRender & _rj & {
	parameter: {cron: "0 2 * * *", retentionPolicy: "age-based", retainAge: "168h"}
	expect: output: spec: {retentionPolicy: "age-based", retainAge: "168h"}
}

"forces a full backup every so many": test.#ComponentRender & _rj & {
	parameter: {cron: "0 2 * * *", fullBackupInterval: 6}
	expect: output: spec: parameters: {"full-backup-interval": "6"} @exact()
}

"trims filesystems keeping nothing": test.#ComponentRender & _rj & {
	parameter: {task: "filesystem-trim", cron: "0 4 * * 0", retain: 0}
	expect: output: spec: {task: "filesystem-trim", retain: 0}
}

"refuses an Application outside vela-system": test.#ComponentRender & _rj & {
	context: {namespace: "shop", appNamespace: "shop"}
	parameter: cron: "0 2 * * *"
	expect: error: =~"only an Application in vela-system makes one"
}

"refuses a backup keeping none": test.#ComponentRender & _rj & {
	parameter: {cron: "0 2 * * *", retain: 0}
	expect: error: =~"retain 0 would remove every backup"
}

"refuses age-based retention without an age": test.#ComponentRender & _rj & {
	parameter: {cron: "0 2 * * *", retentionPolicy: "age-based"}
	expect: error: =~"retentionPolicy age-based needs retainAge"
}

"refuses an age without age-based retention": test.#ComponentRender & _rj & {
	parameter: {cron: "0 2 * * *", retainAge: "168h"}
	expect: error: =~"retainAge only counts with retentionPolicy age-based"
}

"refuses a full backup interval on a snapshot job": test.#ComponentRender & _rj & {
	parameter: {task: "snapshot", cron: "0 2 * * *", fullBackupInterval: 6}
	expect: error: =~"fullBackupInterval is for task backup"
}

"refuses a schedule that isn't five fields": test.#ComponentRender & _rj & {
	parameter: cron: "@daily"
	expect: error: _
}

"scheduled, counting its runs": test.#ComponentStatus & _rj & {
	parameter: cron: "0 2 * * *"
	observed: output: {metadata: name: "nightly-backup", status: executionCount: 12}
	expect: {
		healthy: true
		message: "Scheduled: backup at 0 2 * * *, run 12 times"
		details: {task: "backup", cron: "0 2 * * *", runs: "12"}
	}
}

"scheduled before its first run": test.#ComponentStatus & _rj & {
	parameter: cron: "0 2 * * *"
	observed: output: metadata: name: "nightly-backup"
	expect: {healthy: true, message: "Scheduled: backup at 0 2 * * *, run 0 times"}
}
