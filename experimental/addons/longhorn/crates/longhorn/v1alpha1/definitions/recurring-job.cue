"recurring-job": {
	type:        "component"
	alias:       "Longhorn Recurring Job"
	description: "A Longhorn recurring job: snapshots, backups, snapshot clean-up or filesystem trims on a cron schedule, for the volumes whose StorageClass or claim names it or one of its groups. Made from vela-system only, as Longhorn keeps it in longhorn-system."
	attributes: {
		workload: {
			definition: {
				apiVersion: "longhorn.io/v1beta2"
				kind:       "RecurringJob"
			}
			type: "recurringjobs.longhorn.io"
		}
		status: {
			healthPolicy: #"""
				isHealth: (*context.output.metadata.name | "") != ""
				"""#
			// Longhorn counts the runs, not whether they worked: a backup that failed shows on the volume.
			customStatus: #"""
				$s: *context.output.status | {}
				$spec: *context.output.spec | {}
				message: "Scheduled: \(*$spec.task | "backup") at \(*$spec.cron | ""), run \(*$s.executionCount | 0) times"
				"""#
			details: #"""
				task: *context.output.spec.task | "backup"
				cron: *context.output.spec.cron | ""
				runs: *context.output.status.executionCount | 0
				"""#
		}
	}
}

template: {
	parameter: {
		// +usage=What it does: backup (to the backup target), snapshot (kept beside the volume), snapshot-cleanup (removes snapshots Longhorn made by itself) or filesystem-trim (gives the volume's freed blocks back). Default: backup
		// +ui:label=Task
		// +ui:optionLabel=backup:Backup
		// +ui:optionLabel=snapshot:Snapshot
		// +ui:optionLabel=snapshot-cleanup:Snapshot clean-up
		// +ui:optionLabel=filesystem-trim:Filesystem trim
		task: *"backup" | "snapshot" | "snapshot-cleanup" | "filesystem-trim"
		// +usage=When it runs, in cron syntax, in the managers' time zone (UTC unless set)
		// +ui:label=Schedule
		// +ui:type=Cron
		// +ui:placeholder=0 2 * * *
		cron: =~"^\\S+(\\s+\\S+){4}$"
		// +usage=Snapshots or backups to keep of each volume, the oldest removed first: at least 1 for backup and snapshot. Default: 7
		// +ui:label=Retain
		retain: *7 | int & >=0 & <=250
		// +usage=How retain counts: count-based keeps that many, age-based keeps those younger than retainAge. Longhorn 1.13 and later; 1.12 keeps a count either way
		// +ui:advanced
		// +ui:label=Retention Policy
		// +ui:optionLabel=count-based:By count
		// +ui:optionLabel=age-based:By age
		retentionPolicy?: "count-based" | "age-based"
		// +usage=With age-based retention, how long a snapshot or backup is kept, such as 168h
		// +ui:advanced
		// +ui:label=Retain Age
		// +ui:type=Duration
		// +ui:showWhen=retentionPolicy == "age-based"
		retainAge?: =~"^([0-9]+h)?([0-9]+m)?([0-9]+s)?$"
		// +usage=Volumes it works on at once. Default: 1
		// +ui:advanced
		// +ui:label=Concurrency
		concurrency: *1 | int & >=1
		// +usage=Groups it belongs to, so a class or claim can name the group. default takes every volume that names no job or group of its own
		// +ui:label=Groups
		groups?: [...=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"]
		// +usage=Labels on each snapshot or backup it makes
		// +ui:advanced
		// +ui:label=Labels
		labels?: [string]: string
		// +usage=For backup, how many incremental backups go between full ones; 0 never forces a full one. Default: 0
		// +ui:advanced
		// +ui:label=Full Backup Interval
		// +ui:showWhen=task == "backup"
		fullBackupInterval?: int & >=0
	}

	output: {
		apiVersion: "longhorn.io/v1beta2"
		kind:       "RecurringJob"
		metadata: {name: context.name, namespace: "longhorn-system"}
		spec: {
			name:        context.name
			task:        parameter.task
			cron:        parameter.cron
			retain:      parameter.retain
			concurrency: parameter.concurrency
			groups: *parameter.groups | []
			labels: *parameter.labels | {}
			if parameter.retentionPolicy != _|_ {retentionPolicy: parameter.retentionPolicy}
			if parameter.retainAge != _|_ {retainAge: parameter.retainAge}
			if parameter.fullBackupInterval != _|_ {parameters: "full-backup-interval": "\(parameter.fullBackupInterval)"}
		}
	}

	errs: [
		if context.appNamespace != "vela-system" {"a recurring job lives in longhorn-system and takes any volume that names it, so only an Application in vela-system makes one"},
		if (parameter.task == "backup" || parameter.task == "snapshot") if parameter.retain < 1 {"retain 0 would remove every \(parameter.task) as soon as it is made: keep at least 1"},
		if parameter.retentionPolicy != _|_ if parameter.retentionPolicy == "age-based" if parameter.retainAge == _|_ {"retentionPolicy age-based needs retainAge, such as 168h"},
		if parameter.retainAge != _|_ if (parameter.retentionPolicy == _|_ || (parameter.retentionPolicy & "age-based") == _|_) {"retainAge only counts with retentionPolicy age-based"},
		if parameter.fullBackupInterval != _|_ if parameter.task != "backup" {"fullBackupInterval is for task backup"},
	]
}
