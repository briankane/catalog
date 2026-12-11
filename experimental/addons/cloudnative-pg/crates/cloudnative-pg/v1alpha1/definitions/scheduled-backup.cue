import "strings"

"scheduled-backup": {
	type:        "trait"
	alias:       "Scheduled Postgres Backup"
	description: "Backs a Postgres cluster up on a schedule, through the Barman Cloud Plugin, to the object store its backup names. The cluster component needs backup set; this trait can't see whether it is."
	attributes: {
		appliesToWorkloads: ["clusters.postgresql.cnpg.io"]
		podDisruptive: false
		status: {
			healthPolicy: #"""
				isHealth: context.outputs.backup.status.error == _|_
				"""#
			customStatus: #"""
				_s: *context.outputs.backup.status | {}
				message: [
					if _s.error != _|_ {_s.error},
					if context.outputs.backup.spec.suspend {"Suspended"},
					if _s.lastScheduleTime != _|_ {"Last backup started \(_s.lastScheduleTime), next \(*_s.nextScheduleTime | "not scheduled")"},
					if _s.nextScheduleTime != _|_ {"First backup at \(_s.nextScheduleTime)"},
					"Waiting for CloudNativePG to schedule it",
				][0]
				"""#
			details: #"""
				if context.outputs.backup.status.lastScheduleTime != _|_ {last: context.outputs.backup.status.lastScheduleTime}
				if context.outputs.backup.status.nextScheduleTime != _|_ {next: context.outputs.backup.status.nextScheduleTime}
				"""#
		}
	}
}

template: {
	// CloudNativePG's schedule has a seconds field first; a descriptor such as @daily goes as it is.
	let Schedule = [if strings.HasPrefix(parameter.schedule, "@") {parameter.schedule}, "0 \(parameter.schedule)"][0]

	outputs: backup: {
		apiVersion: "postgresql.cnpg.io/v1"
		kind:       "ScheduledBackup"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			schedule: Schedule
			cluster: name: context.name
			method: "plugin"
			pluginConfiguration: name: "barman-cloud.cloudnative-pg.io"
			target:    parameter.target
			immediate: parameter.immediate
			suspend:   parameter.suspend
			// Each Backup belongs to the ScheduledBackup, so removing the trait removes their records, not the backups.
			backupOwnerReference: "self"
		}
	}

	if !strings.HasPrefix(parameter.schedule, "@") if len(strings.Fields(parameter.schedule)) != 5 {
		_refuse: "schedule takes five fields, minute to weekday: the seconds field is added": true & false
	}

	parameter: {
		// +usage=When to back up, as a cron schedule of five fields (minute, hour, day, month, weekday) in UTC, such as 0 2 * * * for 02:00 every day, or a descriptor such as @daily
		// +ui:label=Schedule
		// +ui:type=Cron
		// +ui:placeholder=0 2 * * *
		schedule: string
		// +usage=Take the first backup as soon as the trait is applied, as well as on schedule
		// +ui:label=Back Up Now
		immediate: *false | bool
		// +usage=Which instance takes the backup: prefer-standby, a replica where there is one, which keeps the load off the primary, or primary. Default: prefer-standby
		// +ui:label=Target
		// +ui:optionLabel=prefer-standby:A replica, if any
		// +ui:optionLabel=primary:The primary
		target: *"prefer-standby" | "primary"
		// +usage=Stop taking backups until it's turned off again
		// +ui:advanced
		// +ui:label=Suspend
		suspend: *false | bool
	}
}
