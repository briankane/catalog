import "vela/test"

_deployment: {
	definition: "flink/v1alpha1/deployment"
	context: {name: "fraud-detector", namespace: "streaming", appName: "fraud"}
}

_jar: "local:///opt/flink/examples/streaming/StateMachineExample.jar"

"an application cluster running one job, with its own account to run as": test.#ComponentRender & _deployment & {
	parameter: job: jarURI: _jar
	expect: {
		output: {
			apiVersion: "flink.apache.org/v1beta1"
			kind:       "FlinkDeployment"
			metadata: {name: "fraud-detector", namespace: "streaming"}
			spec: {
				image:          "flink:1.20"
				flinkVersion:   "v1_20"
				serviceAccount: "fraud-detector-flink"
				flinkConfiguration: {"taskmanager.numberOfTaskSlots": "1"} @exact()
				jobManager: {replicas: 1, resource: {cpu: 1, memory: "1024m"} @exact()} @exact()
				taskManager: {resource: {cpu: 1, memory: "1024m"} @exact()} @exact()
				job: {jarURI: _jar, parallelism: 1, upgradeMode: "stateless", state: "running"} @exact()
				podTemplate?:  _|_
				ingress?:      _|_
				restartNonce?: _|_
			} @exact()
		}
		outputs: {
			"service-account": {kind: "ServiceAccount", metadata: {name: "fraud-detector-flink", namespace: "streaming"}}
			role: {
				kind: "Role"
				metadata: {name: "fraud-detector-flink", namespace: "streaming"}
				rules: [
					{apiGroups: [""], resources: ["pods", "configmaps"], verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]},
					{apiGroups: ["apps"], resources: ["deployments", "deployments/finalizers"], verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]},
				] @exact()
			}
			"role-binding": {
				kind: "RoleBinding"
				metadata: {name: "fraud-detector-flink", namespace: "streaming"}
				roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: "fraud-detector-flink"}
				subjects: [{kind: "ServiceAccount", name: "fraud-detector-flink", namespace: "streaming"}] @exact()
			}
			"pod-monitor"?: _|_
		}
	}
}

"a job's entry class, arguments, parallelism and savepoint to start from": test.#ComponentRender & _deployment & {
	parameter: {
		job: {
			jarURI:                _jar
			entryClass:            "org.example.Fraud"
			args: ["--window", "10s"]
			parallelism:           4
			upgradeMode:           "savepoint"
			initialSavepointPath:  "s3://flink/savepoints/savepoint-1"
			allowNonRestoredState: true
		}
		checkpoints: dir: "s3://flink/checkpoints"
		savepointsDir: "s3://flink/savepoints"
	}
	expect: output: spec: {
		job: {
			jarURI:                _jar
			entryClass:            "org.example.Fraud"
			args: ["--window", "10s"]
			parallelism:           4
			upgradeMode:           "savepoint"
			state:                 "running"
			initialSavepointPath:  "s3://flink/savepoints/savepoint-1"
			allowNonRestoredState: true
		} @exact()
		flinkConfiguration: {
			"state.savepoints.dir":                   "s3://flink/savepoints"
			"execution.checkpointing.savepoint-dir": "s3://flink/savepoints"
		}
	}
}

"a session cluster runs no job of its own": test.#ComponentRender & _deployment & {
	parameter: {mode: "session", taskManager: replicas: 2}
	expect: output: spec: {
		job?: _|_
		taskManager: {replicas: 2, resource: {cpu: 1, memory: "1024m"}} @exact()
	}
}

"refuses a job in session mode": test.#ComponentRender & _deployment & {
	parameter: {mode: "session", job: jarURI: _jar}
	expect: error: =~"job"
}

"refuses application mode without a job": test.#ComponentRender & _deployment & {
	parameter: {}
	expect: error: =~"jarURI"
}

"a job can be suspended": test.#ComponentRender & _deployment & {
	parameter: job: {jarURI: _jar, state: "suspended"}
	expect: output: spec: job: state: "suspended"
}

"resources, slots and replicas for the JobManager and TaskManagers": test.#ComponentRender & _deployment & {
	parameter: {
		job: jarURI: _jar
		jobManager: {cpu: 0.5, memory: "2048m"}
		taskManager: {cpu: 2, memory: "4g", slots: 4, replicas: 3}
	}
	expect: output: spec: {
		jobManager: {replicas: 1, resource: {cpu: 0.5, memory: "2048m"}}
		taskManager: {replicas: 3, resource: {cpu: 2, memory: "4g"}}
		flinkConfiguration: "taskmanager.numberOfTaskSlots": "4"
	}
}

"refuses memory written as a Kubernetes quantity, which Flink reads otherwise": test.#ComponentRender & _deployment & {
	parameter: {job: jarURI: _jar, jobManager: memory: "2Gi"}
	expect: error: =~"2Gi"
}

"checkpoints, at an interval, under both Flink 1 and Flink 2 key names": test.#ComponentRender & _deployment & {
	parameter: {job: jarURI: _jar, checkpoints: {dir: "s3://flink/checkpoints", interval: "30s"}}
	expect: output: spec: flinkConfiguration: {
		"taskmanager.numberOfTaskSlots": "1"
		"state.checkpoints.dir":         "s3://flink/checkpoints"
		"execution.checkpointing.dir":   "s3://flink/checkpoints"
		"execution.checkpointing.interval": "30s"
	} @exact()
}

"high availability keeps its metadata beside the checkpoints": test.#ComponentRender & _deployment & {
	parameter: {job: jarURI: _jar, checkpoints: dir: "s3://flink/checkpoints/", highAvailability: true}
	expect: output: spec: flinkConfiguration: {
		"high-availability.type":       "kubernetes"
		"high-availability.storageDir": "s3://flink/checkpoints/ha"
	}
}

"refuses high availability with nowhere to keep its metadata": test.#ComponentRender & _deployment & {
	parameter: {job: jarURI: _jar, highAvailability: true}
	expect: error: =~"highAvailability needs checkpoints\\.dir"
}

"refuses upgradeMode savepoint with nowhere to write the savepoint": test.#ComponentRender & _deployment & {
	parameter: {job: {jarURI: _jar, upgradeMode: "savepoint"}, checkpoints: dir: "s3://flink/checkpoints"}
	expect: error: =~"upgradeMode savepoint needs savepointsDir"
}

"refuses upgradeMode savepoint without checkpoints, which the operator's webhook refuses": test.#ComponentRender & _deployment & {
	parameter: {job: {jarURI: _jar, upgradeMode: "savepoint"}, savepointsDir: "s3://flink/savepoints"}
	expect: error: =~"upgradeMode savepoint needs checkpoints\\.dir as well"
}

"refuses upgradeMode last-state without checkpoints and high availability": test.#ComponentRender & _deployment & {
	parameter: {job: {jarURI: _jar, upgradeMode: "last-state"}, checkpoints: dir: "s3://flink/checkpoints"}
	expect: error: =~"upgradeMode last-state needs checkpoints\\.dir and highAvailability"
}

"last-state with checkpoints and high availability": test.#ComponentRender & _deployment & {
	parameter: {job: {jarURI: _jar, upgradeMode: "last-state"}, checkpoints: dir: "s3://flink/checkpoints", highAvailability: true}
	expect: output: spec: job: upgradeMode: "last-state"
}

"refuses an image whose tag names another Flink than flinkVersion": test.#ComponentRender & _deployment & {
	parameter: {job: jarURI: _jar, image: "flink:1.19"}
	expect: error: =~"image flink:1\\.19 runs Flink 1\\.19, and flinkVersion is v1_20"
}

"an image and flinkVersion that agree": test.#ComponentRender & _deployment & {
	parameter: {job: jarURI: _jar, image: "registry.example.com/flink:2.1.1-java17", flinkVersion: "v2_1"}
	expect: output: spec: {image: "registry.example.com/flink:2.1.1-java17", flinkVersion: "v2_1"}
}

"an image of your own isn't checked against flinkVersion": test.#ComponentRender & _deployment & {
	parameter: {job: jarURI: "local:///opt/flink/usrlib/fraud.jar", image: "registry.example.com/fraud:3.2.0", flinkVersion: "v1_19"}
	expect: output: spec: image: "registry.example.com/fraud:3.2.0"
}

"refuses a Flink the operator no longer runs": test.#ComponentRender & _deployment & {
	parameter: {job: jarURI: "local:///opt/flink/usrlib/fraud.jar", image: "registry.example.com/fraud:3.2.0", flinkVersion: "v1_14"}
	expect: error: =~"v1_14"
}

"the autoscaler": test.#ComponentRender & _deployment & {
	parameter: {job: jarURI: _jar, autoscaler: {enabled: true, targetUtilization: 0.6}}
	expect: output: spec: flinkConfiguration: {
		"job.autoscaler.enabled":            "true"
		"job.autoscaler.utilization.target": "0.6"
	}
}

"flinkConfiguration wins over what the parameters set": test.#ComponentRender & _deployment & {
	parameter: {job: jarURI: _jar, taskManager: slots: 2, flinkConfiguration: {"taskmanager.numberOfTaskSlots": "8", "pipeline.max-parallelism": "128"}}
	expect: output: spec: flinkConfiguration: {"taskmanager.numberOfTaskSlots": "8", "pipeline.max-parallelism": "128"} @exact()
}

"env reaches the JobManager and TaskManagers": test.#ComponentRender & _deployment & {
	parameter: {job: jarURI: _jar, env: [{name: "REGION", value: "eu-west-1"}]}
	expect: output: spec: flinkConfiguration: {
		"containerized.master.env.REGION":      "eu-west-1"
		"containerized.taskmanager.env.REGION": "eu-west-1"
	}
}

"a service account of your own replaces the one the definition makes": test.#ComponentRender & _deployment & {
	parameter: {job: jarURI: _jar, serviceAccount: "flink"}
	expect: {
		output: spec: serviceAccount: "flink"
		outputs: {
			"service-account"?: _|_
			role?:              _|_
			"role-binding"?:    _|_
		}
	}
}

"monitoring serves Flink's metrics to Prometheus through a PodMonitor": test.#ComponentRender & _deployment & {
	parameter: {job: jarURI: _jar, monitoring: true}
	expect: {
		output: spec: flinkConfiguration: {
			"metrics.reporter.prom.factory.class": "org.apache.flink.metrics.prometheus.PrometheusReporterFactory"
			"metrics.reporter.prom.port":          "9249"
		}
		outputs: "pod-monitor": {
			apiVersion: "monitoring.coreos.com/v1"
			kind:       "PodMonitor"
			metadata: {name: "fraud-detector", namespace: "streaming"}
			spec: {
				selector: matchLabels: {app: "fraud-detector", type: "flink-native-kubernetes"} @exact()
				podMetricsEndpoints: [{portNumber: 9249}] @exact()
			}
		}
	}
}

"volcanoQueue has Volcano schedule each pod, in the queue": test.#ComponentRender & _deployment & {
	parameter: {job: jarURI: _jar, volcanoQueue: "streaming"}
	expect: output: spec: podTemplate: {
		metadata: annotations: {"scheduling.volcano.sh/queue-name": "streaming"} @exact()
		spec: {schedulerName: "volcano"} @exact()
	}
}

"podTemplate merges with volcanoQueue's": test.#ComponentRender & _deployment & {
	parameter: {
		job: jarURI: _jar
		volcanoQueue: "streaming"
		podTemplate: spec: containers: [{name: "flink-main-container", volumeMounts: [{name: "data", mountPath: "/data"}]}]
	}
	expect: output: spec: podTemplate: spec: {
		schedulerName: "volcano"
		containers: [{name: "flink-main-container"}]
	}
}

"ingress and a restart": test.#ComponentRender & _deployment & {
	parameter: {job: jarURI: _jar, ingress: {template: "flink.example.com/{{namespace}}/{{name}}(/|$)(.*)", className: "nginx"}, restartNonce: 2}
	expect: output: spec: {
		ingress: {template: "flink.example.com/{{namespace}}/{{name}}(/|$)(.*)", className: "nginx"} @exact()
		restartNonce: 2
	}
}

// _observed is a FlinkDeployment as the operator reports it.
_observed: {
	_lifecycle: *"STABLE" | string
	_job:       *"RUNNING" | string
	_jm:        *"READY" | string
	_error:     *"" | string
	_gen:       *1 | int
	output: {
		metadata: generation: 1
		spec: {flinkVersion: "v1_20", job: parallelism: 2}
		status: {
			observedGeneration: _gen
			lifecycleState:     _lifecycle
			jobManagerDeploymentStatus: _jm
			clusterInfo: {"flink-version": "1.20.4", "flink-revision": "a1b2c3d"}
			if _job != "" {
				jobStatus: {state: _job, jobId: "8f3c2a", jobName: "State machine job", upgradeSavepointPath: "s3://flink/savepoints/savepoint-8f3c2a-1"}
			}
			if _error != "" {error: _error}
		}
	}
}

_status: _deployment & {parameter: job: {jarURI: _jar, parallelism: 2}}

"healthy while the job runs, naming its parallelism and Flink": test.#ComponentStatus & _status & {
	observed: _observed
	expect: {
		healthy: true
		message: "Running, parallelism 2, Flink 1.20.4"
		details: {
			lifecycle:  "STABLE"
			jobState:   "RUNNING"
			jobId:      "8f3c2a"
			jobManager: "READY"
			savepoint:  "s3://flink/savepoints/savepoint-8f3c2a-1"
			rest:       "fraud-detector-rest.streaming.svc:8081"
		}
	}
}

"healthy once deployed and running, before it is stable": test.#ComponentStatus & _status & {
	observed: _observed & {_lifecycle: "DEPLOYED"}
	expect: healthy: true
}

"healthy when the job has finished": test.#ComponentStatus & _status & {
	observed: _observed & {_job: "FINISHED"}
	expect: {healthy: true, message: "Finished"}
}

"healthy while suspended": test.#ComponentStatus & _status & {
	observed: _observed & {_lifecycle: "SUSPENDED", _job: "SUSPENDED"}
	expect: {healthy: true, message: "Suspended"}
}

"unhealthy when the job fails, with the operator's message": test.#ComponentStatus & _status & {
	observed: _observed & {_lifecycle: "FAILED", _job: "FAILED", _error: #"{"type":"org.apache.flink.kubernetes.operator.exception.ReconciliationException","message":"java.io.FileNotFoundException: /opt/flink/usrlib/missing.jar","additionalMetadata":{}}"#}
	expect: {
		healthy: false
		message: "Failed: java.io.FileNotFoundException: /opt/flink/usrlib/missing.jar"
	}
}

"unhealthy while upgrading": test.#ComponentStatus & _status & {
	observed: _observed & {_lifecycle: "UPGRADING", _job: ""}
	expect: {healthy: false, message: "Upgrading"}
}

"unhealthy while the job restarts": test.#ComponentStatus & _status & {
	observed: _observed & {_lifecycle: "DEPLOYED", _job: "RESTARTING"}
	expect: {healthy: false, message: "Job RESTARTING"}
}

"unhealthy once rolled back, with why": test.#ComponentStatus & _status & {
	observed: _observed & {_lifecycle: "ROLLED_BACK", _error: #"{"message":"Deployment not ready within the readiness timeout"}"#}
	expect: {healthy: false, message: "Rolled back: Deployment not ready within the readiness timeout"}
}

"waiting for the operator to see a change": test.#ComponentStatus & _status & {
	observed: _observed & {_gen: 0}
	expect: {healthy: false, message: "Waiting for the operator"}
}

"unhealthy with why when the operator can't apply a change": test.#ComponentStatus & _status & {
	observed: _observed & {_gen: 0, _error: #"{"type":"org.apache.flink.kubernetes.operator.exception.UpgradeFailureException","message":"Savepoint Error"}"#}
	expect: {healthy: false, message: "Change not applied: Savepoint Error"}
}

"waiting for the operator before any status": test.#ComponentStatus & _status & {
	expect: {healthy: false, message: "Waiting for the operator"}
}

"a session cluster is healthy once its JobManager is ready": test.#ComponentStatus & _deployment & {
	parameter: mode: "session"
	observed: output: {
		metadata: generation: 1
		spec: flinkVersion: "v1_20"
		status: {observedGeneration: 1, lifecycleState: "STABLE", jobManagerDeploymentStatus: "READY"}
	}
	expect: {
		healthy: true
		message: "Session cluster ready"
		details: {jobManager: "READY", rest: "fraud-detector-rest.streaming.svc:8081"}
	}
}

"a session cluster waits for its JobManager": test.#ComponentStatus & _deployment & {
	parameter: mode: "session"
	observed: output: {
		metadata: generation: 1
		spec: flinkVersion: "v1_20"
		status: {observedGeneration: 1, lifecycleState: "DEPLOYED", jobManagerDeploymentStatus: "DEPLOYING"}
	}
	expect: {healthy: false, message: "JobManager DEPLOYING"}
}
