import "vela/test"

_sessionJob: {
	definition: "flink/v1alpha1/session-job"
	context: {name: "top-speed", namespace: "analytics", appName: "analytics"}
}

_jar: "https://repo1.maven.org/maven2/org/apache/flink/flink-examples-streaming/1.20.3/flink-examples-streaming-1.20.3-TopSpeedWindowing.jar"

"a job submitted to a session cluster by its component's name": test.#ComponentRender & _sessionJob & {
	parameter: {deployment: "session", job: jarURI: _jar}
	expect: output: {
		apiVersion: "flink.apache.org/v1beta1"
		kind:       "FlinkSessionJob"
		metadata: {name: "top-speed", namespace: "analytics"}
		spec: {
			deploymentName: "session"
			job: {jarURI: _jar, parallelism: 1, upgradeMode: "stateless", state: "running"} @exact()
			flinkConfiguration?: _|_
			restartNonce?:       _|_
		} @exact()
	}
}

"a job's entry class, arguments, savepoint, configuration and a restart": test.#ComponentRender & _sessionJob & {
	parameter: {
		deployment: "session"
		job: {jarURI: _jar, entryClass: "org.apache.flink.streaming.examples.windowing.TopSpeedWindowing", args: ["--output", "print"], parallelism: 2, upgradeMode: "savepoint", initialSavepointPath: "s3://flink/savepoints/sp-1", allowNonRestoredState: true}
		flinkConfiguration: "execution.checkpointing.interval": "30s"
		restartNonce: 1
	}
	expect: output: spec: {
		job: {entryClass: "org.apache.flink.streaming.examples.windowing.TopSpeedWindowing", args: ["--output", "print"], parallelism: 2, upgradeMode: "savepoint", initialSavepointPath: "s3://flink/savepoints/sp-1", allowNonRestoredState: true}
		flinkConfiguration: {"execution.checkpointing.interval": "30s"} @exact()
		restartNonce: 1
	}
}

"refuses a job with no session cluster to run on": test.#ComponentRender & _sessionJob & {
	parameter: job: jarURI: _jar
	expect: error: =~"deployment"
}

"refuses a jar the operator can't fetch": test.#ComponentRender & _sessionJob & {
	parameter: {deployment: "session", job: jarURI: "local:///opt/flink/examples/streaming/TopSpeedWindowing.jar"}
	expect: error: =~"local:///opt/flink/examples/streaming/TopSpeedWindowing\\.jar"
}

_observedJob: {
	_lifecycle: *"STABLE" | string
	_job:       *"RUNNING" | string
	_error:     *"" | string
	_gen:       *1 | int
	output: {
		metadata: generation: 1
		spec: {deploymentName: "session", job: parallelism: 2}
		status: {
			observedGeneration: _gen
			lifecycleState:     _lifecycle
			if _job != "" {jobStatus: {state: _job, jobId: "c41b7e", jobName: "TopSpeedWindowing"}}
			if _error != "" {error: _error}
		}
	}
}

_jobStatus: _sessionJob & {parameter: {deployment: "session", job: {jarURI: _jar, parallelism: 2}}}

"healthy while the job runs": test.#ComponentStatus & _jobStatus & {
	observed: _observedJob
	expect: {
		healthy: true
		message: "Running on session, parallelism 2"
		details: {lifecycle: "STABLE", jobState: "RUNNING", jobId: "c41b7e", deployment: "session"}
	}
}

"healthy when finished": test.#ComponentStatus & _jobStatus & {
	observed: _observedJob & {_job: "FINISHED"}
	expect: {healthy: true, message: "Finished"}
}

"unhealthy with the operator's error when the session cluster is missing": test.#ComponentStatus & _jobStatus & {
	observed: _observedJob & {_lifecycle: "FAILED", _job: "", _error: #"{"type":"org.apache.flink.kubernetes.operator.exception.MissingSessionJobException","message":"Session cluster session not found"}"#}
	expect: {healthy: false, message: "Failed: Session cluster session not found"}
}

"unhealthy with why when the operator can't apply a change": test.#ComponentStatus & _jobStatus & {
	observed: _observedJob & {_gen: 0, _error: #"{"message":"Job could not be upgraded with savepoint"}"#}
	expect: {healthy: false, message: "Change not applied: Job could not be upgraded with savepoint"}
}

"waiting for the operator before any status": test.#ComponentStatus & _jobStatus & {
	expect: {healthy: false, message: "Waiting for the operator"}
}
