"admin-script": {
	type:        "component"
	description: "Runs weed shell commands on a schedule against a SeaweedFS store in the Application's namespace, such as rebalancing volumes or fixing replication, as a CronJob the operator keeps."
	attributes: {
		workload: {
			definition: {apiVersion: "seaweed.seaweedfs.com/v1", kind: "AdminScript"}
			type: "adminscripts.seaweed.seaweedfs.com"
		}
		status: {
			healthPolicy: #"""
				_ready: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" if c.status == "True" {c}]
				isHealth: len(_ready) > 0
				"""#
			customStatus: #"""
				_s: *context.output.status | {}
				_ready: [if _s.conditions != _|_ for c in _s.conditions if c.type == "Ready" {c}]
				// Before the operator sets Ready, the conditions it did set say why.
				_why: [if len(_ready) == 0 if _s.conditions != _|_ for c in _s.conditions if c.message != _|_ if c.message != "" {c.message}]
				message: [
					for c in _ready if c.status == "True" if _s.phase != _|_ if _s.phase == "Suspended" {"Suspended"},
					for c in _ready if c.status == "True" if _s.active != _|_ if _s.active > 0 {"Running"},
					for c in _ready if c.status == "True" {"Scheduled"},
					for c in _ready if c.message != _|_ if c.message != "" {c.message},
					for c in _ready if c.reason != _|_ {c.reason},
					for m in _why {m},
					"Waiting for the SeaweedFS operator",
				][0]
				"""#
			details: #"""
				schedule: context.output.spec.schedule
				if context.output.status.lastScheduleTime != _|_ {lastScheduled: context.output.status.lastScheduleTime}
				if context.output.status.lastSuccessfulTime != _|_ {lastSucceeded: context.output.status.lastSuccessfulTime}
				if context.output.status.cronJobName != _|_ {cronJob: context.output.status.cronJobName}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "AdminScript"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			clusterRef: name: parameter.cluster
			schedule: parameter.schedule
			script:   parameter.script
			if parameter.timeZone != _|_ {timeZone: parameter.timeZone}
			suspend:                    parameter.suspend
			concurrencyPolicy:          parameter.concurrencyPolicy
			successfulJobsHistoryLimit: parameter.successfulJobsHistoryLimit
			failedJobsHistoryLimit:     parameter.failedJobsHistoryLimit
			backoffLimit:               parameter.backoffLimit
			if parameter.activeDeadlineSeconds != _|_ {activeDeadlineSeconds: parameter.activeDeadlineSeconds}
		}
	}

	parameter: {
		// +usage=The store to run against, made with seaweedfs/v1alpha1/cluster in the Application's namespace
		// +ui:label=Store
		// +ui:placeholder=files
		cluster: string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=When to run, as a cron expression
		// +ui:type=Cron
		// +ui:label=Schedule
		// +ui:placeholder=0 2 * * *
		schedule: string & =~"[^\\s]"
		// +usage=weed shell commands, one per line. Take the lock first for commands that change the store (lock, then unlock last)
		// +ui:type=TextArea
		// +ui:label=Script
		// +ui:placeholder=lock
		script: string & =~"[^\\s]"
		// +usage=The time zone the schedule is read in, by IANA name. Default: the cluster's, usually UTC
		// +ui:label=Time Zone
		// +ui:placeholder=Etc/UTC
		timeZone?: string & =~"^[A-Za-z][A-Za-z0-9_+/-]*$"
		// +usage=Stop scheduling runs, keeping the script
		// +ui:label=Suspend
		suspend: *false | bool
		// +usage=What happens when a run is due while the last is still going: Forbid skips it, Replace stops the last, Allow runs both
		// +ui:advanced
		// +ui:label=Concurrency
		concurrencyPolicy: *"Forbid" | "Allow" | "Replace"
		// +usage=Finished runs kept
		// +ui:advanced
		// +ui:label=Successful Runs Kept
		successfulJobsHistoryLimit: *3 | int & >=0
		// +usage=Failed runs kept
		// +ui:advanced
		// +ui:label=Failed Runs Kept
		failedJobsHistoryLimit: *1 | int & >=0
		// +usage=Retries of a failed run. Default: none, as a script that changed the store halfway is better looked at than run again
		// +ui:advanced
		// +ui:label=Retries
		backoffLimit: *0 | int & >=0
		// +usage=Seconds a run may take before it is stopped
		// +ui:advanced
		// +ui:label=Time Limit (Seconds)
		activeDeadlineSeconds?: int & >=1
	}
}
