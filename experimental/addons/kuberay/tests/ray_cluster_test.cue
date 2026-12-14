import "vela/test"

_cluster: {
	definition: "kuberay/v1alpha1/ray-cluster"
	context: {name: "lab", namespace: "ml", appName: "ray-lab"}
}

_podLabels: {"app.oam.dev/component": "lab", "app.oam.dev/name": "ray-lab"}

// The head as the defaults make it.
_head: {
	serviceType: "ClusterIP"
	rayStartParams: {} @exact()
	template: {
		metadata: {labels: _podLabels @exact()} @exact()
		spec: {
			containers: [{@exact()
				name:  "ray-head"
				image: "rayproject/ray:2.61.0"
				resources: {requests: {cpu: "1", memory: "2Gi"}, limits: {cpu: "1", memory: "2Gi"}} @exact()
				ports: [{name: "gcs-server", containerPort: 6379, protocol: "TCP"}, {name: "dashboard", containerPort: 8265, protocol: "TCP"}, {name: "client", containerPort: 10001, protocol: "TCP"}, {name: "metrics", containerPort: 8080, protocol: "TCP"}, {name: "as-metrics", containerPort: 44217, protocol: "TCP"}, {name: "dash-metrics", containerPort: 44227, protocol: "TCP"}, {name: "serve", containerPort: 8000, protocol: "TCP"}] @exact()
			}] @exact()
		} @exact()
	} @exact()
}

"the least a cluster takes: a head on Ray 2.61.0 with token auth, no workers": test.#ComponentRender & _cluster & {
	expect: output: {
		apiVersion: "ray.io/v1"
		kind:       "RayCluster"
		metadata: {name: "lab", labels: "volcano.sh/queue-name"?: _|_}
		spec: {
			rayVersion: "2.61.0"
			authOptions: {mode: "token"} @exact()
			headGroupSpec: _head
		} @exact()
	}
}

"a CPU worker group: replicas within their bounds, the same image, labels for pod monitors": test.#ComponentRender & _cluster & {
	parameter: workerGroups: [{name: "cpu", replicas: 2, minReplicas: 1, maxReplicas: 4, cpu: "2", memory: "4Gi"}]
	expect: output: spec: {
		workerGroupSpecs: [{@exact()
			groupName:   "cpu"
			replicas:    2
			minReplicas: 1
			maxReplicas: 4
			rayStartParams: {} @exact()
			template: {
				metadata: {labels: _podLabels @exact()} @exact()
				spec: {
					containers: [{@exact()
						name:  "ray-worker"
						image: "rayproject/ray:2.61.0"
						resources: {requests: {cpu: "2", memory: "4Gi"}, limits: {cpu: "2", memory: "4Gi"}} @exact()
					}] @exact()
				} @exact()
			} @exact()
		}] @exact()
	}
}

"a worker group's defaults: one 1 CPU 2Gi replica, from 0 up to its replicas": test.#ComponentRender & _cluster & {
	parameter: workerGroups: [{name: "cpu"}]
	expect: output: spec: {
		workerGroupSpecs: [{
			groupName:   "cpu"
			replicas:    1
			minReplicas: 0
			maxReplicas: 1
			template: spec: containers: [{resources: {requests: {cpu: "1", memory: "2Gi"}, limits: {cpu: "1", memory: "2Gi"}} @exact()}]
		}] @exact()
	}
}

"a GPU worker group asks for nvidia.com/gpu, and goes where GPU nodes are, past their taint": test.#ComponentRender & _cluster & {
	parameter: workerGroups: [{
		name:   "gpu"
		cpu:    "4"
		memory: "16Gi"
		gpu:    1
		nodeSelector: "nvidia.com/gpu.present": "true"
		tolerations: [{key: "nvidia.com/gpu", operator: "Exists", effect: "NoSchedule"}]
	}]
	expect: output: spec: workerGroupSpecs: [{
		template: spec: {
			containers: [{resources: {requests: {cpu: "4", memory: "16Gi"}, limits: {cpu: "4", memory: "16Gi", "nvidia.com/gpu": 1}} @exact()}]
			nodeSelector: {"nvidia.com/gpu.present": "true"} @exact()
			tolerations: [{key: "nvidia.com/gpu", operator: "Exists", effect: "NoSchedule"}] @exact()
		}
	}]
}

"gpuResource and extraResources ask another device, such as HAMi's slices": test.#ComponentRender & _cluster & {
	parameter: workerGroups: [{name: "gpu", gpu: 1, gpuResource: "amd.com/gpu", extraResources: {"nvidia.com/gpumem": "4000"}}]
	expect: output: spec: workerGroupSpecs: [{
		template: spec: containers: [{resources: {
			limits: {cpu: "1", memory: "2Gi", "amd.com/gpu": 1, "nvidia.com/gpumem": "4000"} @exact()
		}}]
	}]
}

"refuses gpuResource without a gpu count": test.#ComponentRender & _cluster & {
	parameter: workerGroups: [{name: "gpu", gpuResource: "amd.com/gpu"}]
	expect: error: =~"workerGroups gpu: gpuResource names the device to count, so set gpu too"
}

"several groups, and numOfHosts for a multi-host slice": test.#ComponentRender & _cluster & {
	parameter: workerGroups: [{name: "cpu", replicas: 2, maxReplicas: 2}, {name: "tpu", numOfHosts: 4, rayStartParams: resources: "'{\"TPU\": 4}'"}]
	expect: output: spec: {
		workerGroupSpecs: [
			{groupName: "cpu", replicas: 2},
			{groupName: "tpu", numOfHosts: 4, rayStartParams: {resources: "'{\"TPU\": 4}'"} @exact()},
		] @exact()
	}
}

"refuses two groups with one name": test.#ComponentRender & _cluster & {
	parameter: workerGroups: [{name: "cpu"}, {name: "cpu"}]
	expect: error: =~"workerGroups: cpu is named twice: each group needs a name of its own"
}

"refuses minReplicas above maxReplicas": test.#ComponentRender & _cluster & {
	parameter: workerGroups: [{name: "cpu", replicas: 2, minReplicas: 3, maxReplicas: 2}]
	expect: error: =~"workerGroups cpu: minReplicas 3 is above maxReplicas 2"
}

"refuses replicas outside minReplicas and maxReplicas": test.#ComponentRender & _cluster & {
	parameter: workerGroups: [{name: "cpu", replicas: 5, maxReplicas: 4}]
	expect: error: =~"workerGroups cpu: replicas 5 is outside minReplicas 0 and maxReplicas 4"
}

"the head's size, service type and start parameters": test.#ComponentRender & _cluster & {
	parameter: head: {cpu: "2", memory: "8Gi", serviceType: "NodePort", rayStartParams: "num-cpus": "0"}
	expect: output: spec: headGroupSpec: {
		serviceType: "NodePort"
		rayStartParams: {"num-cpus": "0"} @exact()
		template: spec: containers: [{resources: {requests: {cpu: "2", memory: "8Gi"}, limits: {cpu: "2", memory: "8Gi"}} @exact()}]
	}
}

"another Ray version and image": test.#ComponentRender & _cluster & {
	parameter: {rayVersion: "2.60.0", image: "rayproject/ray:2.60.0-py312-gpu"}
	expect: output: spec: {
		rayVersion: "2.60.0"
		headGroupSpec: template: spec: containers: [{image: "rayproject/ray:2.60.0-py312-gpu"}]
	}
}

"env on every Ray container, a value or a key of a Secret": test.#ComponentRender & _cluster & {
	parameter: {
		env: [{name: "RAY_GRAFANA_HOST", value: "http://grafana.monitoring:3000"}, {name: "HF_TOKEN", secret: {name: "hf", key: "token"}}]
		workerGroups: [{name: "cpu"}]
	}
	_env: [
		{@exact(), name: "RAY_GRAFANA_HOST", value: "http://grafana.monitoring:3000"},
		{@exact(), name: "HF_TOKEN", valueFrom: {secretKeyRef: {name: "hf", key: "token"} @exact()} @exact()},
	]
	expect: output: spec: {
		headGroupSpec: template: spec: containers: [{env: _env @exact()}]
		workerGroupSpecs: [{template: spec: containers: [{env: _env @exact()}]}]
	}
}

"refuses an env entry with both a value and a Secret": test.#ComponentRender & _cluster & {
	parameter: env: [{name: "X", value: "1", secret: {name: "s", key: "k"}}]
	expect: error: =~"env X sets both value and secret: give one"
}

"volumes from a claim, a ConfigMap and a Secret, mounted on every Ray container": test.#ComponentRender & _cluster & {
	parameter: {
		volumes: [
			{name: "data", mountPath: "/data", claim: "datasets"},
			{name: "conf", mountPath: "/etc/app", configMap: "app-config"},
			{name: "keys", mountPath: "/etc/keys", secret: "keys", readOnly: true},
		]
		workerGroups: [{name: "cpu"}]
	}
	_mounts: [
		{@exact(), name: "data", mountPath: "/data"},
		{@exact(), name: "conf", mountPath: "/etc/app"},
		{@exact(), name: "keys", mountPath: "/etc/keys", readOnly: true},
	]
	_volumes: [
		{@exact(), name: "data", persistentVolumeClaim: {claimName: "datasets"} @exact()},
		{@exact(), name: "conf", configMap: {name: "app-config"} @exact()},
		{@exact(), name: "keys", secret: {secretName: "keys"} @exact()},
	]
	expect: output: spec: {
		headGroupSpec: template: spec: {containers: [{volumeMounts: _mounts @exact()}], volumes: _volumes @exact()}
		workerGroupSpecs: [{template: spec: {containers: [{volumeMounts: _mounts @exact()}], volumes: _volumes @exact()}}]
	}
}

"refuses a volume with no source, or more than one": test.#ComponentRender & _cluster & {
	parameter: volumes: [{name: "data", mountPath: "/data", claim: "a", secret: "b"}]
	expect: error: =~"volumes data: give one of claim, newClaim, configMap or secret"
}

"autoscaling turns on Ray's autoscaler, v2, with idle termination": test.#ComponentRender & _cluster & {
	parameter: {
		autoscaling: {idleTimeoutSeconds: 120, upscalingMode: "Conservative", idleTermination: {timeoutSeconds: 3600, policy: "Delete"}}
		workerGroups: [{name: "cpu", replicas: 0, maxReplicas: 4}]
	}
	expect: output: spec: {
		enableInTreeAutoscaling: true
		autoscalerOptions: {version: "v2", idleTimeoutSeconds: 120, upscalingMode: "Conservative"} @exact()
		idleTerminationOptions: {timeoutSeconds: 3600, policy: "Delete"} @exact()
		workerGroupSpecs: [{replicas: 0, minReplicas: 0, maxReplicas: 4}]
	}
}

"autoscaling's defaults, and no idle termination unless asked": test.#ComponentRender & _cluster & {
	parameter: autoscaling: {}
	expect: output: spec: {
		enableInTreeAutoscaling: true
		autoscalerOptions: {version: "v2", idleTimeoutSeconds: 60, upscalingMode: "Default"} @exact()
		idleTerminationOptions?: _|_
	}
}

"auth disabled turns Ray's token auth off": test.#ComponentRender & _cluster & {
	parameter: auth: "disabled"
	expect: output: spec: {
		authOptions: {mode: "disabled"} @exact()
	}
}

"authSecret names the token Secret instead of one KubeRay makes per cluster, so a pod monitor can read it": test.#ComponentRender & _cluster & {
	parameter: authSecret: "ray-token"
	expect: output: spec: {
		authOptions: {mode: "token", secretName: "ray-token"} @exact()
	}
}

"refuses authSecret with auth disabled, which has no token": test.#ComponentRender & _cluster & {
	parameter: {auth: "disabled", authSecret: "ray-token"}
	expect: error: =~"authSecret holds the token auth token asks for: with auth disabled there is none, so drop it or set auth token"
}

// KubeRay adds its own head ports only to a head with none, so the head names them all: KubeRay's (GCS, dashboard,
// client, metrics) and the autoscaler's and dashboard's metrics, which KubeRay's Grafana dashboards read.
"the head names KubeRay's ports and the autoscaler and dashboard metrics ports": test.#ComponentRender & _cluster & {
	expect: output: spec: headGroupSpec: template: spec: containers: [{
		ports: [{name: "gcs-server", containerPort: 6379, protocol: "TCP"}, {name: "dashboard", containerPort: 8265, protocol: "TCP"}, {name: "client", containerPort: 10001, protocol: "TCP"}, {name: "metrics", containerPort: 8080, protocol: "TCP"}, {name: "as-metrics", containerPort: 44217, protocol: "TCP"}, {name: "dash-metrics", containerPort: 44227, protocol: "TCP"}, {name: "serve", containerPort: 8000, protocol: "TCP"}] @exact()
	}]
}

"volcanoQueue puts the cluster in a Volcano queue, gang scheduled": test.#ComponentRender & _cluster & {
	parameter: volcanoQueue: "research"
	expect: output: metadata: {
		labels: {"ray.io/scheduler-name": "volcano", "volcano.sh/queue-name": "research"}
	}
}

"imagePullSecrets and a service account on every Ray pod": test.#ComponentRender & _cluster & {
	parameter: {imagePullSecrets: ["mirror"], serviceAccountName: "ray", workerGroups: [{name: "cpu"}]}
	expect: output: spec: {
		headGroupSpec: template: spec: {imagePullSecrets: [{name: "mirror"}] @exact(), serviceAccountName: "ray"}
		workerGroupSpecs: [{template: spec: {imagePullSecrets: [{name: "mirror"}] @exact(), serviceAccountName: "ray"}}]
	}
}

// Kueue sets suspend and the scale gates, and the autoscaler writes workersToDelete: never rendered, so a re-apply
// can't undo them.
"never renders suspend, scaleStrategy or managedBy, whatever is set": test.#ComponentRender & _cluster & {
	parameter: {autoscaling: {}, workerGroups: [{name: "cpu", replicas: 0, maxReplicas: 4}]}
	expect: output: spec: {
		suspend?:   _|_
		managedBy?: _|_
		workerGroupSpecs: [{scaleStrategy?: _|_, suspend?: _|_}]
	}
}

"refuses a cpu that isn't a quantity": test.#ComponentRender & _cluster & {
	parameter: head: cpu: "two"
	expect: error: =~"two"
}

// Status, from what KubeRay reports.
_ready: [
	{type: "HeadPodReady", status: "True", reason: "HeadPodRunningAndReady"},
	{type: "RayClusterProvisioned", status: "True", reason: "AllPodRunningAndReadyFirstTime"},
]

"waiting before KubeRay reports on it": test.#ComponentStatus & _cluster & {
	expect: {healthy: false, message: "Waiting for KubeRay"}
}

"starting while the head pod isn't ready": test.#ComponentStatus & _cluster & {
	observed: output: status: {
		conditions: [{type: "HeadPodReady", status: "False", reason: "ContainersNotReady", message: "containers with unready status: [ray-head]"}]
		desiredWorkerReplicas: 1
		readyWorkerReplicas:   0
	}
	expect: {healthy: false, message: "Starting: head not ready (ContainersNotReady)", details: {state: "Starting", workers: "0 of 1 ready"}}
}

"starting while workers come up behind a ready head": test.#ComponentStatus & _cluster & {
	observed: output: status: {
		conditions: [{type: "HeadPodReady", status: "True"}, {type: "RayClusterProvisioned", status: "False", reason: "RayClusterPodsProvisioning"}]
		desiredWorkerReplicas: 2
		readyWorkerReplicas:   1
	}
	expect: {healthy: false, message: "Starting: 1 of 2 workers ready"}
}

"ready, counting workers, CPU and GPU, with the dashboard's service in the details": test.#ComponentStatus & _cluster & {
	observed: output: status: {
		conditions:            _ready
		state:                 "ready"
		desiredWorkerReplicas: 2
		readyWorkerReplicas:   2
		desiredCPU:            "3"
		desiredMemory:         "6Gi"
		desiredGPU:            "1"
		head: serviceName: "lab-head-svc"
	}
	expect: {
		healthy: true
		message: "Ready: 2 of 2 workers, 3 CPU, 1 GPU"
		details: {
			state:       "Ready"
			workers:     "2 of 2 ready"
			cpu:         "3"
			memory:      "6Gi"
			gpu:         "1"
			headService: "lab-head-svc"
			dashboard:   "lab-head-svc:8265"
		}
	}
}

"ready with no GPU leaves the GPU out": test.#ComponentStatus & _cluster & {
	observed: output: status: {conditions: _ready, desiredWorkerReplicas: 1, readyWorkerReplicas: 1, desiredCPU: "2", desiredGPU: "0"}
	expect: {healthy: true, message: "Ready: 1 of 1 workers, 2 CPU"}
}

"ready under the autoscaler, with its range": test.#ComponentStatus & _cluster & {
	parameter: {autoscaling: {}, workerGroups: [{name: "cpu", replicas: 0, maxReplicas: 4}]}
	observed: output: status: {conditions: _ready, desiredWorkerReplicas: 2, readyWorkerReplicas: 2, minWorkerReplicas: 0, maxWorkerReplicas: 4, desiredCPU: "3"}
	expect: {healthy: true, message: "Ready: 2 workers (0 to 4), 3 CPU"}
}

"a head-only cluster is ready with no workers": test.#ComponentStatus & _cluster & {
	observed: output: status: {conditions: _ready, desiredWorkerReplicas: 0, readyWorkerReplicas: 0, desiredCPU: "1"}
	expect: {healthy: true, message: "Ready: head only, 1 CPU"}
}

"suspended, by Kueue or for being idle": test.#ComponentStatus & _cluster & {
	observed: output: status: {
		conditions: [{type: "RayClusterSuspended", status: "True", reason: "RayClusterSuspended"}]
		state: "suspended"
	}
	expect: {healthy: false, message: "Suspended (a Kueue queue, or idle)", details: state: "Suspended"}
}

"unhealthy when a pod can't be made, with KubeRay's message": test.#ComponentStatus & _cluster & {
	observed: output: status: conditions: [
		{type: "HeadPodReady", status: "True"},
		{type: "ReplicaFailure", status: "True", reason: "FailedCreateWorkerPod", message: "pods \"lab-cpu-x\" is forbidden: exceeded quota"},
	]
	expect: {healthy: false, message: "Failed: pods \"lab-cpu-x\" is forbidden: exceeded quota", details: state: "Failed"}
}

"ready from state alone where the status conditions gate is off": test.#ComponentStatus & _cluster & {
	observed: output: status: {state: "ready", desiredWorkerReplicas: 1, readyWorkerReplicas: 1, desiredCPU: "2"}
	expect: {healthy: true, message: "Ready: 1 of 1 workers, 2 CPU"}
}

"one worker under the autoscaler is a worker": test.#ComponentStatus & _cluster & {
	parameter: {autoscaling: {}, workerGroups: [{name: "cpu", replicas: 1, maxReplicas: 4}]}
	observed: output: status: {conditions: _ready, desiredWorkerReplicas: 1, readyWorkerReplicas: 1, minWorkerReplicas: 0, maxWorkerReplicas: 4, desiredCPU: "2"}
	expect: {healthy: true, message: "Ready: 1 worker (0 to 4), 2 CPU"}
}
