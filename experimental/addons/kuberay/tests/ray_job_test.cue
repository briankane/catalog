import "vela/test"

_job: {
	definition: "kuberay/v1alpha1/ray-job"
	context: {name: "pi", namespace: "ml", appName: "ray-batch"}
}

"the least a job takes: an entrypoint, on a cluster of its own shut down when it finishes": test.#ComponentRender & _job & {
	parameter: entrypoint: "python /home/ray/samples/pi.py"
	expect: output: {
		apiVersion: "ray.io/v1"
		kind:       "RayJob"
		metadata: {name: "pi", labels: "volcano.sh/queue-name"?: _|_}
		spec: {
			entrypoint:               "python /home/ray/samples/pi.py"
			submissionMode:           "K8sJobMode"
			shutdownAfterJobFinishes: true
			ttlSecondsAfterFinished:  0
			backoffLimit:             0
			rayClusterSpec: {
				rayVersion: "2.61.0"
				authOptions: {mode: "token"} @exact()
				headGroupSpec: {
					serviceType: "ClusterIP"
					template: {
						metadata: {
							labels: {"app.oam.dev/component": "pi", "app.oam.dev/name": "ray-batch"} @exact()
						}
						spec: containers: [{name: "ray-head", image: "rayproject/ray:2.61.0"}]
					}
				}
			} @exact()
		} @exact()
	}
}

"refuses a job with no entrypoint": test.#ComponentRender & _job & {
	expect: error: =~"entrypoint"
}

"runtimeEnv becomes Ray's runtime environment YAML": test.#ComponentRender & _job & {
	parameter: {
		entrypoint: "python train.py"
		runtimeEnv: {workingDir: "https://github.com/example/jobs/archive/main.zip", pip: ["torch==2.9.0", "datasets"], envVars: EPOCHS: "3"}
	}
	expect: output: spec: runtimeEnvYAML: """
		env_vars:
		  EPOCHS: "3"
		pip:
		  - torch==2.9.0
		  - datasets
		working_dir: https://github.com/example/jobs/archive/main.zip

		"""
}

"no runtimeEnv, no runtimeEnvYAML": test.#ComponentRender & _job & {
	parameter: entrypoint: "python x.py"
	expect: output: spec: runtimeEnvYAML?: _|_
}

"HTTPMode, retries, a deadline, and the entrypoint's own CPU and GPU": test.#ComponentRender & _job & {
	parameter: {
		entrypoint:            "python x.py"
		submissionMode:        "HTTPMode"
		backoffLimit:          2
		activeDeadlineSeconds: 3600
		entrypointResources: {cpu: 1, gpu: 0.5}
	}
	expect: output: spec: {
		submissionMode:        "HTTPMode"
		backoffLimit:          2
		activeDeadlineSeconds: 3600
		entrypointNumCpus:     1
		entrypointNumGpus:     0.5
	}
}

"keeps the cluster after the job when asked, with no ttl": test.#ComponentRender & _job & {
	parameter: {entrypoint: "python x.py", shutdownAfterJobFinishes: false}
	expect: output: spec: {shutdownAfterJobFinishes: false, ttlSecondsAfterFinished?: _|_}
}

"keeps the finished cluster around for a while before deleting it": test.#ComponentRender & _job & {
	parameter: {entrypoint: "python x.py", ttlSecondsAfterFinished: 600}
	expect: output: spec: {shutdownAfterJobFinishes: true, ttlSecondsAfterFinished: 600}
}

"refuses a ttl on a cluster that is kept": test.#ComponentRender & _job & {
	parameter: {entrypoint: "python x.py", shutdownAfterJobFinishes: false, ttlSecondsAfterFinished: 600}
	expect: error: =~"ttlSecondsAfterFinished deletes the cluster that long after the job: it needs shutdownAfterJobFinishes"
}

"the job's cluster takes the ray-cluster component's settings": test.#ComponentRender & _job & {
	parameter: {
		entrypoint: "python x.py"
		cluster: {
			head: cpu: "2"
			workerGroups: [{name: "gpu", gpu: 1}]
			auth: "disabled"
		}
	}
	expect: output: spec: rayClusterSpec: {
		authOptions: mode: "disabled"
		headGroupSpec: template: spec: containers: [{resources: limits: cpu: "2"}]
		workerGroupSpecs: [{groupName: "gpu", template: spec: containers: [{resources: limits: "nvidia.com/gpu": 1}]}]
	}
}

"refuses what ray-cluster refuses, under cluster": test.#ComponentRender & _job & {
	parameter: {entrypoint: "python x.py", cluster: workerGroups: [{name: "cpu"}, {name: "cpu"}]}
	expect: error: =~"cluster.workerGroups: cpu is named twice: each group needs a name of its own"
}

"refuses authSecret with auth disabled, under cluster": test.#ComponentRender & _job & {
	parameter: {entrypoint: "python x.py", cluster: {auth: "disabled", authSecret: "ray-token"}}
	expect: error: =~"cluster.authSecret holds the token auth token asks for"
}

"volcanoQueue labels the job, which KubeRay gang-schedules with its cluster": test.#ComponentRender & _job & {
	parameter: {entrypoint: "python x.py", cluster: volcanoQueue: "research"}
	expect: output: metadata: labels: {"ray.io/scheduler-name": "volcano", "volcano.sh/queue-name": "research"}
}

// A RayJob that deleted itself would be made again by KubeVela, and run again; and Kueue sets suspend.
"never renders deletionStrategy, suspend, clusterSelector or managedBy": test.#ComponentRender & _job & {
	parameter: entrypoint: "python x.py"
	expect: output: spec: {
		deletionStrategy?: _|_
		suspend?:          _|_
		clusterSelector?:  _|_
		managedBy?:        _|_
	}
}

// Status: healthy unless it fails, so a workflow waits with the wait step, not on the component.
"healthy before KubeRay reports on it": test.#ComponentStatus & _job & {
	parameter: entrypoint: "python x.py"
	expect: {healthy: true, message: "Waiting for KubeRay"}
}

"healthy while the cluster starts": test.#ComponentStatus & _job & {
	parameter: entrypoint: "python x.py"
	observed: output: status: {jobDeploymentStatus: "Initializing", rayClusterName: "pi-x7k2p"}
	expect: {healthy: true, message: "Starting the cluster pi-x7k2p", details: {deployment: "Initializing", cluster: "pi-x7k2p"}}
}

"healthy while it waits for its cluster to be admitted": test.#ComponentStatus & _job & {
	parameter: entrypoint: "python x.py"
	observed: output: status: jobDeploymentStatus: "Waiting"
	expect: {healthy: true, message: "Starting the cluster"}
}

"healthy while it runs, with Ray's job status and the dashboard": test.#ComponentStatus & _job & {
	parameter: entrypoint: "python x.py"
	observed: output: status: {
		jobDeploymentStatus: "Running"
		jobStatus:           "RUNNING"
		jobId:               "pi-8hx2n"
		rayClusterName:      "pi-x7k2p"
		dashboardURL:        "pi-x7k2p-head-svc.ml.svc.cluster.local:8265"
		startTime:           "2026-12-13T10:00:00Z"
	}
	expect: {
		healthy: true
		message: "Running (job RUNNING) on pi-x7k2p"
		details: {
			deployment: "Running"
			job:        "RUNNING"
			jobId:      "pi-8hx2n"
			cluster:    "pi-x7k2p"
			dashboard:  "pi-x7k2p-head-svc.ml.svc.cluster.local:8265"
			started:    "2026-12-13T10:00:00Z"
		}
	}
}

"healthy and succeeded once complete": test.#ComponentStatus & _job & {
	parameter: entrypoint: "python x.py"
	observed: output: status: {
		jobDeploymentStatus: "Complete"
		jobStatus:           "SUCCEEDED"
		jobId:               "pi-8hx2n"
		startTime:           "2026-12-13T10:00:00Z"
		endTime:             "2026-12-13T10:03:10Z"
		succeeded:           1
	}
	expect: {healthy: true, message: "Succeeded (job pi-8hx2n)", details: {deployment: "Complete", job: "SUCCEEDED", started: "2026-12-13T10:00:00Z", ended: "2026-12-13T10:03:10Z", succeeded: "1"}}
}

"healthy while it retries": test.#ComponentStatus & _job & {
	parameter: entrypoint: "python x.py"
	observed: output: status: {jobDeploymentStatus: "Retrying", failed: 1}
	expect: {healthy: true, message: "Retrying after 1 failed attempt", details: failed: "1"}
}

"healthy while suspended, saying it may wait in a queue": test.#ComponentStatus & _job & {
	parameter: entrypoint: "python x.py"
	observed: output: status: jobDeploymentStatus: "Suspended"
	expect: {healthy: true, message: "Suspended (waiting in a queue?)"}
}

"unhealthy once failed, with Ray's reason and message": test.#ComponentStatus & _job & {
	parameter: entrypoint: "python x.py"
	observed: output: status: {
		jobDeploymentStatus: "Failed"
		jobStatus:           "FAILED"
		reason:              "AppFailed"
		message:             "Job entrypoint command failed with exit code 1"
		failed:              1
	}
	expect: {healthy: false, message: "Failed: AppFailed: Job entrypoint command failed with exit code 1", details: {deployment: "Failed", job: "FAILED", failed: "1"}}
}

"unhealthy when KubeRay refuses the spec": test.#ComponentStatus & _job & {
	parameter: entrypoint: "python x.py"
	observed: output: status: {jobDeploymentStatus: "ValidationFailed", reason: "ValidationFailed", message: "The RayJob spec is invalid"}
	expect: {healthy: false, message: "Failed: ValidationFailed: The RayJob spec is invalid"}
}

"leaves out the logs KubeRay appends to a failed job's message": test.#ComponentStatus & _job & {
	parameter: entrypoint: "python x.py"
	observed: output: status: {jobDeploymentStatus: "Failed", reason: "AppFailed", message: "Job entrypoint command failed with exit code 3, last available logs (truncated to 20,000 chars):\nRunning entrypoint for job pi-fgff8"}
	expect: {healthy: false, message: "Failed: AppFailed: Job entrypoint command failed with exit code 3; its logs are in the dashboard or the submitter Job's pod"}
}

"keeps the first line of a message Ray writes over many": test.#ComponentStatus & _job & {
	parameter: entrypoint: "python x.py"
	observed: output: status: {jobDeploymentStatus: "Failed", reason: "AppFailed", message: "Unexpected error occurred: 1 worker(s) were killed due to the node running low on memory\nOOM kill reason: Memory usage exceeded threshold"}
	expect: {healthy: false, message: "Failed: AppFailed: Unexpected error occurred: 1 worker(s) were killed due to the node running low on memory; more in the dashboard"}
}
