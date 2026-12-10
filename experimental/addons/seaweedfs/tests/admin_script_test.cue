import "vela/test"

_script: {
	definition: "seaweedfs/v1alpha1/admin-script"
	context: {name: "rebalance", namespace: "shop"}
}

"runs weed shell commands against a store on a schedule, with the operator's safe defaults": test.#ComponentRender & _script & {
	parameter: {cluster: "files", schedule: "0 2 * * *", script: "lock\nvolume.balance -force\nunlock\n"}
	expect: output: {
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "AdminScript"
		metadata: {name: "rebalance", namespace: "shop"}
		spec: {
			clusterRef: {name: "files"} @exact()
			schedule:                   "0 2 * * *"
			script:                     "lock\nvolume.balance -force\nunlock\n"
			suspend:                    false
			concurrencyPolicy:          "Forbid"
			successfulJobsHistoryLimit: 3
			failedJobsHistoryLimit:     1
			backoffLimit:               0
			timeZone?:                  _|_
			activeDeadlineSeconds?:     _|_
			credentialsSecret?:         _|_
			serviceAccountName?:        _|_
			image?:                     _|_
		}
	}
}

"takes the time zone, limits and suspension as asked": test.#ComponentRender & _script & {
	parameter: {
		cluster:                    "files", schedule:         "30 3 * * 0", script:    "volume.fix.replication"
		timeZone:                   "Europe/Dublin", suspend:  true, concurrencyPolicy: "Replace"
		successfulJobsHistoryLimit: 1, failedJobsHistoryLimit: 5, backoffLimit:         2, activeDeadlineSeconds: 3600
	}
	expect: output: spec: {timeZone: "Europe/Dublin", suspend: true, concurrencyPolicy: "Replace", successfulJobsHistoryLimit: 1, failedJobsHistoryLimit: 5, backoffLimit: 2, activeDeadlineSeconds: 3600}
}

"refuses an empty script": test.#ComponentRender & _script & {
	parameter: {cluster: "files", schedule: "0 2 * * *", script: "  "}
	expect: error: =~"script"
}

"refuses a concurrency policy the operator doesn't know": test.#ComponentRender & _script & {
	parameter: {cluster: "files", schedule: "0 2 * * *", script: "lock", concurrencyPolicy: "Queue"}
	expect: error: =~"Queue"
}

"refuses a run limit of zero seconds": test.#ComponentRender & _script & {
	parameter: {cluster: "files", schedule: "0 2 * * *", script: "lock", activeDeadlineSeconds: 0}
	expect: error: =~"activeDeadlineSeconds"
}

"healthy while scheduled, naming when it last ran and succeeded": test.#ComponentStatus & _script & {
	parameter: {cluster: "files", schedule: "0 2 * * *", script: "lock"}
	observed: output: status: {
		phase:              "Active"
		cronJobName:        "rebalance-adminscript"
		lastScheduleTime:   "2026-12-10T02:00:00Z"
		lastSuccessfulTime: "2026-12-10T02:01:13Z"
		conditions: [{type: "Ready", status: "True", reason: "Scheduled", message: "CronJob scheduling"}]
	}
	expect: {
		healthy: true
		message: "Scheduled"
		details: {schedule: "0 2 * * *", lastScheduled: "2026-12-10T02:00:00Z", lastSucceeded: "2026-12-10T02:01:13Z", cronJob: "rebalance-adminscript"}
	}
}

"says when a run is going": test.#ComponentStatus & _script & {
	parameter: {cluster: "files", schedule: "0 2 * * *", script: "lock"}
	observed: output: status: {phase: "Active", active: 1, conditions: [{type: "Ready", status: "True", reason: "Scheduled"}]}
	expect: {healthy: true, message: "Running"}
}

"healthy but says so when suspended": test.#ComponentStatus & _script & {
	parameter: {cluster: "files", schedule: "0 2 * * *", script: "lock", suspend: true}
	observed: output: status: {phase: "Suspended", conditions: [{type: "Ready", status: "True", reason: "Suspended"}]}
	expect: {healthy: true, message: "Suspended", details: {lastScheduled?: _|_, lastSucceeded?: _|_}}
}

"says why while the store isn't there": test.#ComponentStatus & _script & {
	parameter: {cluster: "files", schedule: "0 2 * * *", script: "lock"}
	observed: output: status: {phase: "Pending", conditions: [{type: "Ready", status: "False", reason: "ClusterNotFound", message: "Seaweed files not found in shop"}]}
	expect: {healthy: false, message: "Seaweed files not found in shop"}
}

"waits for the operator before it reports anything": test.#ComponentStatus & _script & {
	parameter: {cluster: "files", schedule: "0 2 * * *", script: "lock"}
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for the SeaweedFS operator"}
}
