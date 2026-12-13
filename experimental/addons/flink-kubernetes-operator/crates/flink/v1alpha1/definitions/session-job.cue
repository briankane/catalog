"session-job": {
	type:        "component"
	alias:       "Flink Session Job"
	description: "A Flink job submitted to a session cluster, a flink/v1alpha1/deployment component in session mode, from a jar the operator fetches. It reports the job's state as its health."
	attributes: {
		workload: {
			definition: {
				apiVersion: "flink.apache.org/v1beta1"
				kind:       "FlinkSessionJob"
			}
			type: "flinksessionjobs.flink.apache.org"
		}
		status: {
			healthPolicy: #"""
				_s: *context.output.status | {}
				_behind: (*_s.observedGeneration | 0) < (*context.output.metadata.generation | 0)
				_life: *_s.lifecycleState | ""
				_job: *_s.jobStatus.state | ""
				isHealth: !_behind && _life != "" && [
					if _life == "FAILED" || _life == "ROLLED_BACK" || _job == "FAILED" {false},
					if _life == "SUSPENDED" || _job == "FINISHED" {true},
					_job == "RUNNING" && (_life == "STABLE" || _life == "DEPLOYED"),
				][0]
				"""#
			customStatus: #"""
				import "regexp"

				_s: *context.output.status | {}
				_behind: (*_s.observedGeneration | 0) < (*context.output.metadata.generation | 0)
				_life: *_s.lifecycleState | ""
				_job: *_s.jobStatus.state | ""
				_err: *_s.error | ""
				_why: [if _err =~ "\"message\":\"" {regexp.FindSubmatch("\"message\":\"((?:[^\"\\\\]|\\\\.)*)\"", _err)[1]}, _err][0]
				message: [
					// The operator leaves a change it can't apply unobserved, with its error.
					if _behind if _err != "" {"Change not applied: \(_why)"},
					if _behind || _life == "" {"Waiting for the operator"},
					if _life == "ROLLED_BACK" {"Rolled back: \(_why)"},
					if _life == "FAILED" || _job == "FAILED" {"Failed: \(_why)"},
					if _life == "SUSPENDED" {"Suspended"},
					if _job == "FINISHED" {"Finished"},
					if _life == "UPGRADING" {"Upgrading"},
					if _life == "ROLLING_BACK" {"Rolling back"},
					if _job == "RUNNING" if _life == "STABLE" || _life == "DEPLOYED" {"Running on \(context.output.spec.deploymentName), parallelism \(*context.output.spec.job.parallelism | 1)"},
					if _job != "" {"Job \(_job)"},
					"Submitting to \(context.output.spec.deploymentName)",
				][0]
				"""#
			details: #"""
				$s: *context.output.status | {}
				if $s.lifecycleState != _|_ {lifecycle: $s.lifecycleState}
				if $s.jobStatus.state != _|_ {jobState: $s.jobStatus.state}
				if $s.jobStatus.jobId != _|_ {jobId: $s.jobStatus.jobId}
				if $s.jobStatus.upgradeSavepointPath != _|_ {savepoint: $s.jobStatus.upgradeSavepointPath}
				deployment: context.output.spec.deploymentName
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "flink.apache.org/v1beta1"
		kind:       "FlinkSessionJob"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			deploymentName: parameter.deployment
			job: {
				jarURI:      parameter.job.jarURI
				parallelism: parameter.job.parallelism
				upgradeMode: parameter.job.upgradeMode
				state:       parameter.job.state
				for k in ["entryClass", "args", "initialSavepointPath", "allowNonRestoredState"] if parameter.job[k] != _|_ {(k): parameter.job[k]}
			}
			if parameter.flinkConfiguration != _|_ {flinkConfiguration: parameter.flinkConfiguration}
			if parameter.restartNonce != _|_ {restartNonce: parameter.restartNonce}
		}
	}

	parameter: {
		// +usage=The session cluster to submit to: a flink/v1alpha1/deployment component in session mode, by its name, in the same namespace
		// +ui:label=Session Cluster
		// +ui:placeholder=session
		deployment: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The job to run
		// +ui:label=Job
		job: {
			// +usage=The job's jar, as an http(s):// or s3:// URL the operator fetches and uploads to the session cluster
			// +ui:label=Jar URI
			// +ui:placeholder=https://repo.example.com/jobs/top-speed.jar
			jarURI: =~"^(https?|s3|s3a|gs|abfss?|hdfs|file)://"
			// +usage=The job's main class, where the jar's manifest names none
			// +ui:label=Entry Class
			// +ui:placeholder=org.example.Main
			entryClass?: string
			// +usage=Arguments to the job's main method
			// +ui:label=Arguments
			args?: [...string]
			// +usage=How many parallel instances each of the job's operators runs. Default: 1
			// +ui:label=Parallelism
			parallelism: *1 | int & >=1
			// +usage=How a change to the job reaches it: stateless starts it again empty, savepoint takes a savepoint and starts from it, last-state starts from the latest checkpoint. The session cluster's configuration must give it where
			// +ui:label=Upgrade Mode
			// +ui:optionLabel=stateless:Stateless
			// +ui:optionLabel=savepoint:Savepoint
			// +ui:optionLabel=last-state:Last State
			upgradeMode: *"stateless" | "savepoint" | "last-state"
			// +usage=Whether the job runs: running, or suspended to stop it, keeping its state for a later start as upgradeMode keeps it
			// +ui:label=State
			// +ui:optionLabel=running:Running
			// +ui:optionLabel=suspended:Suspended
			state: *"running" | "suspended"
			// +usage=A savepoint or checkpoint to start the job from the first time
			// +ui:advanced
			// +ui:label=Initial Savepoint Path
			// +ui:placeholder=s3://flink/savepoints/savepoint-1
			initialSavepointPath?: string
			// +usage=Start from a savepoint holding state no operator of the job claims, dropping that state
			// +ui:advanced
			// +ui:label=Allow Non-Restored State
			allowNonRestoredState?: bool
		}
		// +usage=Flink configuration for this job alone, such as its checkpoint interval
		// +ui:advanced
		// +ui:label=Flink Configuration
		flinkConfiguration?: [string]: string
		// +usage=Change it to restart the job, as its upgradeMode upgrades it
		// +ui:advanced
		// +ui:label=Restart Nonce
		restartNonce?: int
	}
}
