import "vela/test"

_scheduled: {
	definition: "spark/v1alpha1/scheduled-application"
	context: {name: "nightly-pi", namespace: "batch"}
	parameter: {
		schedule: *"0 2 * * *" | _
		template: {
			mainClass:           *"org.apache.spark.examples.SparkPi" | _
			mainApplicationFile: *"local:///opt/spark/examples/jars/spark-examples.jar" | _
			...
		}
		...
	}
}

_ssc: {
	runAsNonRoot:             true
	runAsUser:                185
	runAsGroup:               185
	allowPrivilegeEscalation: false
	capabilities: drop: ["ALL"]
	seccompProfile: type: "RuntimeDefault"
}

"a nightly run of the application's shape, with upstream's defaults": test.#ComponentRender & _scheduled & {
	expect: output: {
		apiVersion: "sparkoperator.k8s.io/v1beta2"
		kind:       "ScheduledSparkApplication"
		metadata: name: "nightly-pi"
		spec: {
			schedule:                  "0 2 * * *"
			concurrencyPolicy:         "Allow"
			suspend:                   false
			successfulRunHistoryLimit: 1
			failedRunHistoryLimit:     1
			template: {
				type:                "Scala"
				image:               "apache/spark:4.2.1"
				sparkVersion:        "4.2.1"
				mainClass:           "org.apache.spark.examples.SparkPi"
				mainApplicationFile: "local:///opt/spark/examples/jars/spark-examples.jar"
				restartPolicy: {type: "Never"} @exact()
				driver: {cores: 1, memory: "512m", serviceAccount: "spark", securityContext: _ssc} @exact()
				executor: {cores: 1, memory: "512m", instances: 1, securityContext: _ssc} @exact()
			} @exact()
		} @exact()
	}
}

"every few minutes, one at a time, in a time zone, keeping more history": test.#ComponentRender & _scheduled & {
	parameter: {
		schedule:                  "@every 10m"
		timeZone:                  "Europe/Dublin"
		concurrencyPolicy:         "Forbid"
		successfulRunHistoryLimit: 3
		failedRunHistoryLimit:     5
	}
	expect: output: spec: {
		schedule:                  "@every 10m"
		timeZone:                  "Europe/Dublin"
		concurrencyPolicy:         "Forbid"
		successfulRunHistoryLimit: 3
		failedRunHistoryLimit:     5
	}
}

"suspend stops new runs": test.#ComponentRender & _scheduled & {
	parameter: suspend: true
	expect: output: spec: suspend: true
}

"the template carries the application's whole shape": test.#ComponentRender & _scheduled & {
	parameter: template: {
		type:                "Python"
		mainApplicationFile: "local:///opt/app/etl.py"
		arguments: ["--full"]
		driver: env: [{name: "AWS_ACCESS_KEY_ID", secret: {name: "s3", key: "access-key"}}]
		executor: {instances: 2, gpu: quantity: 1}
		volumes: [{name: "script", mountPath: "/opt/app", from: configMap: "etl-script"}]
		volcano: queue:                      "nightly"
		dynamicAllocation: maxExecutors:     4
		sparkConf: "spark.eventLog.enabled": "true"
		deps: jars: ["local:///opt/app/extra.jar"]
		restartPolicy: {type: "OnFailure", onFailureRetries: 2}
	}
	expect: output: spec: template: {
		type: "Python"
		arguments: ["--full"]
		driver: {
			env: [{name: "AWS_ACCESS_KEY_ID", valueFrom: secretKeyRef: {name: "s3", key: "access-key"}}] @exact()
		}
		executor: {instances: 2, gpu: {name: "nvidia.com/gpu", quantity: 1}}
		volumes: [{name: "script", configMap: name: "etl-script"}] @exact()
		driver: {
			volumeMounts: [{name: "script", mountPath: "/opt/app"}] @exact()
		}
		batchScheduler: "volcano"
		batchSchedulerOptions: {queue: "nightly"} @exact()
		dynamicAllocation: {enabled: true, maxExecutors: 4} @exact()
		sparkConf: {"spark.eventLog.enabled": "true"} @exact()
		deps: {jars: ["local:///opt/app/extra.jar"]} @exact()
		restartPolicy: {type: "OnFailure", onFailureRetries: 2} @exact()
	}
}

"never renders suspend, a TTL, the global nodeSelector or a pod template into the runs": test.#ComponentRender & _scheduled & {
	expect: output: spec: template: {
		suspend?:           _|_
		timeToLiveSeconds?: _|_
		nodeSelector?:      _|_
		mode?:              _|_
		driver: template?: _|_
	}
}

"refuses a schedule that is neither cron nor @every": test.#ComponentRender & _scheduled & {
	parameter: schedule: "nightly"
	expect: error:       =~"nightly"
}

"refuses an owned sparkConf key in the template too": test.#ComponentRender & _scheduled & {
	parameter: template: sparkConf: "spark.kubernetes.namespace": "kube-system"
	expect: error: =~"sparkConf spark.kubernetes.namespace is the operator's to set"
}

"refuses OnFailure without retries in the template too": test.#ComponentRender & _scheduled & {
	parameter: template: restartPolicy: type: "OnFailure"
	expect: error: =~"restartPolicy OnFailure needs onFailureRetries"
}

"refuses an env entry with both a value and a Secret in the template too": test.#ComponentRender & _scheduled & {
	parameter: template: executor: env: [{name: "X", value: "1", secret: {name: "s", key: "k"}}]
	expect: error: =~"executor env X sets both value and secret: give one"
}

"not healthy until the operator has validated it": test.#ComponentStatus & _scheduled & {
	expect: {healthy: false, message: "Waiting for the Spark operator to validate the schedule", details: {state: "NEW", schedule: "0 2 * * *"}}
}

"not healthy while validating": test.#ComponentStatus & _scheduled & {
	observed: output: status: scheduleState: "Validating"
	expect: {healthy: false, message: "Waiting for the Spark operator to validate the schedule"}
}

"not healthy when the schedule fails validation, saying why": test.#ComponentStatus & _scheduled & {
	observed: output: status: {scheduleState: "FailedValidation", reason: "failed to parse schedule: expected 5 to 6 fields"}
	expect: {healthy: false, message: "Failed validation: failed to parse schedule: expected 5 to 6 fields", details: state: "FailedValidation"}
}

"healthy once scheduled, with the next run": test.#ComponentStatus & _scheduled & {
	observed: output: status: {scheduleState: "Scheduled", nextRun: "2026-12-14T02:00:00Z"}
	expect: {healthy: true, message: "Next run at 2026-12-14T02:00:00Z", details: {state: "Scheduled", nextRun: "2026-12-14T02:00:00Z"}}
}

"healthy with the last run that succeeded": test.#ComponentStatus & _scheduled & {
	observed: output: status: {
		scheduleState: "Scheduled"
		nextRun:       "2026-12-14T02:00:00Z"
		lastRun:       "2026-12-13T02:00:00Z"
		lastRunName:   "nightly-pi-1765591200000000000"
		pastSuccessfulRunNames: ["nightly-pi-1765591200000000000"]
	}
	expect: {
		healthy: true
		message: "Next run at 2026-12-14T02:00:00Z; last run nightly-pi-1765591200000000000 succeeded"
		details: {state: "Scheduled", schedule: "0 2 * * *", nextRun: "2026-12-14T02:00:00Z", lastRun: "2026-12-13T02:00:00Z", lastRunName: "nightly-pi-1765591200000000000", succeeded: "nightly-pi-1765591200000000000"} @exact()
	}
}

// A failed run doesn't make the schedule unhealthy: the schedule is doing its job, and the run is its own.
"healthy with the last run that failed, saying so": test.#ComponentStatus & _scheduled & {
	observed: output: status: {
		scheduleState: "Scheduled"
		nextRun:       "2026-12-14T02:00:00Z"
		lastRunName:   "nightly-pi-2"
		pastSuccessfulRunNames: ["nightly-pi-1"]
		pastFailedRunNames: ["nightly-pi-2"]
	}
	expect: {healthy: true, message: "Next run at 2026-12-14T02:00:00Z; last run nightly-pi-2 failed", details: {succeeded: "nightly-pi-1", failed: "nightly-pi-2"}}
}

"healthy with the last run still going": test.#ComponentStatus & _scheduled & {
	observed: output: status: {scheduleState: "Scheduled", nextRun: "2026-12-14T02:00:00Z", lastRunName: "nightly-pi-3"}
	expect: message: "Next run at 2026-12-14T02:00:00Z; last run nightly-pi-3 running"
}

"healthy and suspended, saying so": test.#ComponentStatus & _scheduled & {
	parameter: suspend: true
	observed: output: status: {scheduleState: "Scheduled", nextRun: "2026-12-14T02:00:00Z"}
	expect: {healthy: true, message: "Suspended: no new runs"}
}

"refuses an owned sparkConf key beside ordinary ones in the template too": test.#ComponentRender & _scheduled & {
	parameter: template: sparkConf: {"spark.sql.shuffle.partitions": "64", "spark.kubernetes.namespace": "kube-system"}
	expect: error: =~"sparkConf spark.kubernetes.namespace is the operator's to set"
}
