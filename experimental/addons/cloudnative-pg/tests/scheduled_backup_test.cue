import "vela/test"

_scheduled: {
	definition: "cloudnative-pg/v1alpha1/scheduled-backup"
	context: {name: "orders-db", namespace: "shop", appName: "shop"}
	workload: {apiVersion: "postgresql.cnpg.io/v1", kind: "Cluster", metadata: name: "orders-db"}
}

"a nightly backup through the Barman Cloud Plugin, from a standby where there is one": test.#TraitRender & _scheduled & {
	parameter: schedule: "0 2 * * *"
	expect: outputs: backup: {
		apiVersion: "postgresql.cnpg.io/v1"
		kind:       "ScheduledBackup"
		metadata: {name: "orders-db", namespace: "shop"}
		spec: {
			schedule: "0 0 2 * * *"
			cluster: {name: "orders-db"} @exact()
			method: "plugin"
			pluginConfiguration: {name: "barman-cloud.cloudnative-pg.io"} @exact()
			target:               "prefer-standby"
			immediate:            false
			suspend:              false
			backupOwnerReference: "self"
		} @exact()
	}
}

"immediate, from the primary, suspended": test.#TraitRender & _scheduled & {
	parameter: {schedule: "@daily", immediate: true, target: "primary", suspend: true}
	expect: outputs: backup: spec: {schedule: "@daily", immediate: true, target: "primary", suspend: true}
}

"refuses CloudNativePG's six-field form, which the five-field one is turned into": test.#TraitRender & _scheduled & {
	parameter: schedule: "0 0 2 * * *"
	expect: error:       =~"schedule takes five fields, minute to weekday: the seconds field is added"
}

"healthy, with the last and next backup": test.#TraitStatus & _scheduled & {
	parameter: schedule: "0 2 * * *"
	observed: outputs: backup: status: {lastCheckTime: "2026-12-11T02:00:00Z", lastScheduleTime: "2026-12-11T02:00:00Z", nextScheduleTime: "2026-12-12T02:00:00Z"}
	expect: {
		healthy: true
		message: "Last backup started 2026-12-11T02:00:00Z, next 2026-12-12T02:00:00Z"
		details: {last: "2026-12-11T02:00:00Z", next: "2026-12-12T02:00:00Z"}
	}
}

"healthy before the first run": test.#TraitStatus & _scheduled & {
	parameter: schedule: "0 2 * * *"
	observed: outputs: backup: status: nextScheduleTime: "2026-12-12T02:00:00Z"
	expect: {
		healthy: true
		message: "First backup at 2026-12-12T02:00:00Z"
	}
}

"suspended says so": test.#TraitStatus & _scheduled & {
	parameter: {schedule: "0 2 * * *", suspend: true}
	observed: outputs: backup: status: lastCheckTime: "2026-12-11T02:00:00Z"
	expect: {
		healthy: true
		message: "Suspended"
	}
}

"unhealthy with the operator's error": test.#TraitStatus & _scheduled & {
	parameter: schedule: "0 2 * * *"
	observed: outputs: backup: status: error: "cannot use plugin backup: no plugin barman-cloud.cloudnative-pg.io in the cluster"
	expect: {
		healthy: false
		message: "cannot use plugin backup: no plugin barman-cloud.cloudnative-pg.io in the cluster"
	}
}
