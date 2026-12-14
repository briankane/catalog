import "vela/test"

_app: {
	definition: "spark/v1alpha1/application"
	context: {name: "spark-pi", namespace: "batch"}
	parameter: {
		mainApplicationFile: *"local:///opt/spark/examples/jars/spark-examples.jar" | _
		...
	}
}

// What every driver and executor container runs with: apache/spark's own user, nothing more.
_sc: {
	runAsNonRoot:             true
	runAsUser:                185
	runAsGroup:               185
	allowPrivilegeEscalation: false
	capabilities: drop: ["ALL"]
	seccompProfile: type: "RuntimeDefault"
}

"the least an application takes: SparkPi on the Spark image the operator runs, one executor": test.#ComponentRender & _app & {
	parameter: mainClass: "org.apache.spark.examples.SparkPi"
	expect: output: {
		apiVersion: "sparkoperator.k8s.io/v1beta2"
		kind:       "SparkApplication"
		metadata: name: "spark-pi"
		spec: {
			type:                "Scala"
			image:               "apache/spark:4.2.1"
			sparkVersion:        "4.2.1"
			mainClass:           "org.apache.spark.examples.SparkPi"
			mainApplicationFile: "local:///opt/spark/examples/jars/spark-examples.jar"
			restartPolicy: {type: "Never"} @exact()
			driver: {cores: 1, memory: "512m", serviceAccount: "spark", securityContext: _sc} @exact()
			executor: {cores: 1, memory: "512m", instances: 1, securityContext: _sc} @exact()
		} @exact()
	}
}

"a PySpark job with arguments, its Python file and dependencies": test.#ComponentRender & _app & {
	parameter: {
		type:                "Python"
		image:               "apache/spark:4.2.1-python3"
		mainApplicationFile: "local:///opt/app/etl.py"
		arguments: ["--date", "2026-12-13"]
		deps: {pyFiles: ["local:///opt/app/lib.zip"], packages: ["org.apache.hadoop:hadoop-aws:3.4.1"]}
	}
	expect: output: spec: {
		type:                "Python"
		image:               "apache/spark:4.2.1-python3"
		mainClass?:          _|_
		mainApplicationFile: "local:///opt/app/etl.py"
		arguments: ["--date", "2026-12-13"]
		deps: {pyFiles: ["local:///opt/app/lib.zip"], packages: ["org.apache.hadoop:hadoop-aws:3.4.1"]} @exact()
	}
}

"driver and executor sizes, requests and limits": test.#ComponentRender & _app & {
	parameter: {
		driver: {cores: 2, coreRequest: "1500m", coreLimit: "2", memory: "2g", memoryOverhead: "512m", javaOptions: "-XX:+UseG1GC"}
		executor: {instances: 3, cores: 4, memory: "8g", deleteOnTermination: false}
	}
	expect: output: spec: {
		driver: {cores: 2, coreRequest: "1500m", coreLimit: "2", memory: "2g", memoryOverhead: "512m", javaOptions: "-XX:+UseG1GC", serviceAccount: "spark", securityContext: _sc} @exact()
		executor: {instances: 3, cores: 4, memory: "8g", deleteOnTermination: false, securityContext: _sc} @exact()
	}
}

"env takes a value, or a key of a Secret, never the Secret's value": test.#ComponentRender & _app & {
	parameter: {
		driver: env: [{name: "STAGE", value: "prod", valueFrom?: _|_}, {name: "AWS_ACCESS_KEY_ID", secret: {name: "s3", key: "access-key"}}]
		executor: env: [{name: "AWS_SECRET_ACCESS_KEY", secret: {name: "s3", key: "secret-key"}}]
	}
	expect: output: spec: {
		driver: {
			env: [
				{name: "STAGE", value: "prod", valueFrom?: _|_},
				{name: "AWS_ACCESS_KEY_ID", valueFrom: secretKeyRef: {name: "s3", key: "access-key"}, value?: _|_},
			] @exact()
		}
		executor: {
			env: [{name: "AWS_SECRET_ACCESS_KEY", valueFrom: secretKeyRef: {name: "s3", key: "secret-key"}}] @exact()
		}
	}
}

"refuses an env entry with both a value and a Secret": test.#ComponentRender & _app & {
	parameter: driver: env: [{name: "X", value: "1", secret: {name: "s", key: "k"}}]
	expect: error: =~"driver env X sets both value and secret: give one"
}

"volumes of each kind, mounted where they are asked for": test.#ComponentRender & _app & {
	parameter: volumes: [
		{name: "script", mountPath: "/opt/app", from: configMap: "etl-script"},
		{name: "creds", mountPath: "/etc/creds", readOnly: true, mountOn: "driver", from: secret: "gcs-key"},
		{name: "data", mountPath: "/data", mountOn: "executor", from: persistentVolumeClaim: "spark-data"},
		{name: "scratch", mountPath: "/scratch", from: emptyDir: sizeLimit: "10Gi"},
	]
	expect: output: spec: {
		volumes: [
			{name: "script", configMap: {name: "etl-script"}, secret?: _|_, emptyDir?: _|_},
			{name: "creds", secret: secretName: "gcs-key"},
			{name: "data", persistentVolumeClaim: claimName: "spark-data"},
			{name: "scratch", emptyDir: sizeLimit: "10Gi"},
		] @exact()
		driver: {
			volumeMounts: [
				{name: "script", mountPath: "/opt/app", readOnly?: _|_},
				{name: "creds", mountPath: "/etc/creds", readOnly: true, subPath?: _|_},
				{name: "scratch", mountPath: "/scratch"},
			] @exact()
		}
		executor: {
			volumeMounts: [
				{name: "script", mountPath: "/opt/app", readOnly?: _|_},
				{name: "data", mountPath: "/data"},
				{name: "scratch", mountPath: "/scratch"},
			] @exact()
		}
	}
}

"refuses a volume with no source": test.#ComponentRender & _app & {
	parameter: volumes: [{name: "x", mountPath: "/x"}]
	expect: error: =~"volume x needs from: a Secret, a ConfigMap, a PersistentVolumeClaim, a new claim or an empty directory"
}

"GPUs on the executors, as nvidia.com/gpu unless named": test.#ComponentRender & _app & {
	parameter: {
		executor: gpu: quantity: 1
		driver: gpu: {name: "amd.com/gpu", quantity: 1}
	}
	expect: output: spec: {
		executor: {
			gpu: {name: "nvidia.com/gpu", quantity: 1} @exact()
		}
		driver: {
			gpu: {name: "amd.com/gpu", quantity: 1} @exact()
		}
	}
}

"refuses a GPU resource that isn't a vendor's gpu": test.#ComponentRender & _app & {
	parameter: executor: gpu: {name: "nvidia.com/mig-1g.5gb", quantity: 1}
	expect: error: =~"nvidia.com/mig-1g.5gb"
}

"placement for the driver and executors alone: node labels, tolerations, a priority class, labels and annotations": test.#ComponentRender & _app & {
	parameter: {
		driver: {nodeSelector: pool: "spark", priorityClassName: "batch-high", labels: team: "data", annotations: "example.com/owner": "data"}
		executor: tolerations: [{key: "spot", operator: "Exists", effect: "NoSchedule"}]
	}
	expect: output: spec: {
		driver: {
			nodeSelector: {pool: "spark"} @exact()
			priorityClassName: "batch-high"
			labels: {team: "data"} @exact()
			annotations: {"example.com/owner": "data"} @exact()
		}
		executor: {
			tolerations: [{key: "spot", operator: "Exists", effect: "NoSchedule"}] @exact()
		}
	}
}

"volcano gang-schedules the run in a queue": test.#ComponentRender & _app & {
	parameter: volcano: {queue: "analytics", priorityClassName: "batch-high"}
	expect: output: spec: {
		batchScheduler: "volcano"
		batchSchedulerOptions: {queue: "analytics", priorityClassName: "batch-high"} @exact()
	}
}

"volcano with nothing set names the scheduler alone": test.#ComponentRender & _app & {
	parameter: volcano: {}
	expect: output: spec: {batchScheduler: "volcano", batchSchedulerOptions?: _|_}
}

"dynamic allocation between a floor and a ceiling of executors": test.#ComponentRender & _app & {
	parameter: dynamicAllocation: {minExecutors: 1, maxExecutors: 10}
	expect: output: spec: {
		dynamicAllocation: {enabled: true, minExecutors: 1, maxExecutors: 10} @exact()
	}
}

"sparkConf, hadoopConf and their ConfigMaps pass through": test.#ComponentRender & _app & {
	parameter: {
		sparkConf: {"spark.eventLog.enabled": "true", "spark.eventLog.dir": "s3a://logs/spark"}
		hadoopConf: {"fs.s3a.endpoint": "http://seaweedfs-s3.storage:8333", "fs.s3a.path.style.access": "true"}
		sparkConfigMap:  "spark-defaults"
		hadoopConfigMap: "core-site"
	}
	expect: output: spec: {
		sparkConf: {"spark.eventLog.enabled": "true", "spark.eventLog.dir": "s3a://logs/spark"} @exact()
		hadoopConf: {"fs.s3a.endpoint": "http://seaweedfs-s3.storage:8333", "fs.s3a.path.style.access": "true"} @exact()
		sparkConfigMap:  "spark-defaults"
		hadoopConfigMap: "core-site"
	}
}

"refuses sparkConf moving the driver to another namespace": test.#ComponentRender & _app & {
	parameter: sparkConf: "spark.kubernetes.namespace": "kube-system"
	expect: error: =~"sparkConf spark.kubernetes.namespace is the operator's to set"
}

"refuses sparkConf naming the driver's credentials": test.#ComponentRender & _app & {
	parameter: sparkConf: "spark.kubernetes.authenticate.driver.serviceAccountName": "admin"
	expect: error: =~"sparkConf spark.kubernetes.authenticate.driver.serviceAccountName is the operator's to set"
}

"refuses sparkConf setting the operator's own pod labels": test.#ComponentRender & _app & {
	parameter: sparkConf: "spark.kubernetes.driver.label.sparkoperator.k8s.io/launched-by-spark-operator": "false"
	expect: error: =~"sparkConf spark.kubernetes.driver.label.sparkoperator.k8s.io/launched-by-spark-operator is the operator's to set"
}

"refuses sparkConf naming a pod template": test.#ComponentRender & _app & {
	parameter: sparkConf: "spark.kubernetes.executor.podTemplateFile": "/tmp/t.yaml"
	expect: error: =~"sparkConf spark.kubernetes.executor.podTemplateFile is the operator's to set"
}

"refuses sparkConf naming the driver pod": test.#ComponentRender & _app & {
	parameter: sparkConf: "spark.kubernetes.driver.pod.name": "x"
	expect: error: =~"sparkConf spark.kubernetes.driver.pod.name is the operator's to set"
}

"restartPolicy OnFailure with its retries": test.#ComponentRender & _app & {
	parameter: restartPolicy: {type: "OnFailure", onFailureRetries: 3, onFailureRetryInterval: 10, onSubmissionFailureRetries: 5, onSubmissionFailureRetryInterval: 20}
	expect: output: spec: {
		restartPolicy: {type: "OnFailure", onFailureRetries: 3, onFailureRetryInterval: 10, onSubmissionFailureRetries: 5, onSubmissionFailureRetryInterval: 20} @exact()
	}
}

"refuses OnFailure without retries, which would never retry": test.#ComponentRender & _app & {
	parameter: restartPolicy: type: "OnFailure"
	expect: error: =~"restartPolicy OnFailure needs onFailureRetries"
}

"advanced: Python version, proxy user, pull policy and pull secrets": test.#ComponentRender & _app & {
	parameter: {pythonVersion: "3", proxyUser: "etl", imagePullPolicy: "Always", imagePullSecrets: ["registry"]}
	expect: output: spec: {pythonVersion: "3", proxyUser: "etl", imagePullPolicy: "Always", imagePullSecrets: ["registry"]}
}

// KubeVela applies a custom resource as a JSON merge patch: suspend and the global nodeSelector are Kueue's, a TTL
// deletes a run KubeVela makes again, and a pod template or sidecar turns a Spark job into any pod at all.
"never renders suspend, a TTL, the global nodeSelector, mode or a pod template, whatever is set": test.#ComponentRender & _app & {
	parameter: {
		volcano: queue: "q"
		driver: nodeSelector: pool: "spark"
		dynamicAllocation: maxExecutors: 4
	}
	expect: output: spec: {
		suspend?:           _|_
		timeToLiveSeconds?: _|_
		nodeSelector?:      _|_
		mode?:              _|_
		managedBy?:         _|_
		driver: template?:    _|_
		executor: template?:  _|_
		driver: sidecars?:    _|_
		driver: hostNetwork?: _|_
	}
}

"refuses a memory Spark can't read": test.#ComponentRender & _app & {
	parameter: driver: memory: "2Gi"
	expect: error: =~"2Gi"
}

// Status: healthy unless the run failed; the message says where it is.
_status: {
	_state: string
	_extra: {...}
	out: {applicationState: {state: _state}} & _extra
}

"healthy before the operator picks it up": test.#ComponentStatus & _app & {
	expect: {healthy: true, message: "Waiting for the Spark operator to pick it up", details: state: "NEW"}
}

"healthy once submitted": test.#ComponentStatus & _app & {
	observed: output: status: (_status & {_state: "SUBMITTED", _extra: {submissionAttempts: 1, driverInfo: podName: "spark-pi-driver"}}).out
	expect: {healthy: true, message: "Submitted", details: {state: "SUBMITTED", driverPod: "spark-pi-driver"}}
}

"healthy while running, counting the running executors": test.#ComponentStatus & _app & {
	observed: output: status: (_status & {_state: "RUNNING", _extra: {
		sparkApplicationId: "spark-1a2b3c"
		executionAttempts:  1
		driverInfo: {podName: "spark-pi-driver", webUIServiceName: "spark-pi-ui-svc", webUIPort: 4040}
		executorState: {"spark-pi-exec-1": "RUNNING", "spark-pi-exec-2": "RUNNING", "spark-pi-exec-3": "PENDING"}
	}}).out
	expect: {
		healthy: true
		message: "Running: 2 executors"
		details: {state: "RUNNING", applicationId: "spark-1a2b3c", driverPod: "spark-pi-driver", sparkUI: "spark-pi-ui-svc:4040", executors: "1 PENDING, 2 RUNNING", attempts: "1"} @exact()
	}
}

"running with one executor says so": test.#ComponentStatus & _app & {
	observed: output: status: (_status & {_state: "RUNNING", _extra: executorState: "spark-pi-exec-1": "RUNNING"}).out
	expect: message: "Running: 1 executor"
}

"running before any executor starts": test.#ComponentStatus & _app & {
	observed: output: status: (_status & {_state: "RUNNING"}).out
	expect: message: "Running: starting executors"
}

"healthy once completed, with when": test.#ComponentStatus & _app & {
	observed: output: status: (_status & {_state: "COMPLETED", _extra: {terminationTime: "2026-12-13T10:05:12Z", executorState: "spark-pi-exec-1": "COMPLETED"}}).out
	expect: {healthy: true, message: "Completed at 2026-12-13T10:05:12Z", details: {state: "COMPLETED", finished: "2026-12-13T10:05:12Z", executors: "1 COMPLETED"}}
}

"healthy while finishing": test.#ComponentStatus & _app & {
	observed: output: status: (_status & {_state: "SUCCEEDING"}).out
	expect: {healthy: true, message: "Finishing"}
}

"healthy while suspended in a queue": test.#ComponentStatus & _app & {
	observed: output: status: (_status & {_state: "SUSPENDED"}).out
	expect: {healthy: true, message: "Suspended: waiting in a queue"}
}

"healthy while suspending": test.#ComponentStatus & _app & {
	observed: output: status: (_status & {_state: "SUSPENDING"}).out
	expect: message: "Suspended: waiting in a queue"
}

"healthy while resuming": test.#ComponentStatus & _app & {
	observed: output: status: (_status & {_state: "RESUMING"}).out
	expect: {healthy: true, message: "Resuming"}
}

"healthy while it runs again after a change": test.#ComponentStatus & _app & {
	observed: output: status: (_status & {_state: "INVALIDATING"}).out
	expect: {healthy: true, message: "Running again after a change"}
}

"healthy while waiting to run again": test.#ComponentStatus & _app & {
	observed: output: status: (_status & {_state: "PENDING_RERUN", _extra: executionAttempts: 2}).out
	expect: {healthy: true, message: "Waiting to run again (attempt 2 done)"}
}

"healthy while failing, as a retry may follow": test.#ComponentStatus & _app & {
	observed: output: status: (_status & {_state: "FAILING", _extra: applicationState: errorMessage: "driver container failed with ExitCode: 1"}).out
	expect: {healthy: true, message: "Failing: driver container failed with ExitCode: 1"}
}

"not healthy once failed, saying why": test.#ComponentStatus & _app & {
	observed: output: status: (_status & {_state: "FAILED", _extra: {applicationState: errorMessage: "driver container failed with ExitCode: 1, Reason: Error", terminationTime: "2026-12-13T10:05:12Z"}}).out
	expect: {healthy: false, message: "Failed: driver container failed with ExitCode: 1, Reason: Error", details: state: "FAILED"}
}

"not healthy when it can't be submitted, saying why": test.#ComponentStatus & _app & {
	observed: output: status: (_status & {_state: "SUBMISSION_FAILED", _extra: applicationState: errorMessage: "serviceaccounts \"spark\" not found"}).out
	expect: {healthy: false, message: "Submission failed: serviceaccounts \"spark\" not found"}
}

"failed without a message still says failed": test.#ComponentStatus & _app & {
	observed: output: status: (_status & {_state: "FAILED"}).out
	expect: {healthy: false, message: "Failed"}
}

"an unknown driver state": test.#ComponentStatus & _app & {
	observed: output: status: (_status & {_state: "UNKNOWN"}).out
	expect: {healthy: true, message: "The driver's state is unknown"}
}

"refuses an owned sparkConf key beside ordinary ones": test.#ComponentRender & _app & {
	parameter: sparkConf: {"spark.sql.shuffle.partitions": "64", "spark.kubernetes.namespace": "kube-system"}
	expect: error: =~"sparkConf spark.kubernetes.namespace is the operator's to set"
}
