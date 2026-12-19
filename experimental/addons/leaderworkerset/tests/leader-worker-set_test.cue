import "vela/test"

_g: {
	definition: "leaderworkerset/v1alpha1/leader-worker-set"
	context: {name: "llama", appName: "serving", namespace: "ml-team", appNamespace: "ml-team"}
	parameter: image: "vllm/vllm-openai:v0.34.0"
}

"renders one group of two, the leader running the workers' template, recreated whole when a pod fails": test.#ComponentRender & _g & {
	expect: {
		output: {
			apiVersion: "leaderworkerset.x-k8s.io/v1"
			kind:       "LeaderWorkerSet"
			metadata: name: "llama"
			spec: {
				replicas:      1
				startupPolicy: "LeaderCreated"
				leaderWorkerTemplate: {
					size:          2
					restartPolicy: "RecreateGroupOnPodRestart"
					workerTemplate: spec: {
						containers: [{name: "main", image: "vllm/vllm-openai:v0.34.0"}] @exact()
					} @exact()
				} @exact()
			} @exact()
		}
		outputs: service?: _|_
	}
}

"maps the container: command, args, env from values and Secrets, ports, resources and GPUs": test.#ComponentRender & _g & {
	parameter: {
		command: ["vllm", "serve"]
		args: ["Qwen/Qwen2.5-0.5B-Instruct", "--tensor-parallel-size", "2"]
		env: [{name: "VLLM_LOGGING_LEVEL", value: "INFO"}, {name: "HF_TOKEN", secret: {name: "hf-token", key: "HF_TOKEN"}}]
		ports: [{port: 8000, name: "http"}]
		resources: {requests: {cpu: "4", memory: "16Gi"}, limits: memory: "32Gi"}
		gpus:         1
		sharedMemory: "2Gi"
	}
	expect: output: spec: leaderWorkerTemplate: workerTemplate: spec: {
		containers: [{
			name:  "main"
			image: "vllm/vllm-openai:v0.34.0"
			command: ["vllm", "serve"]
			args: ["Qwen/Qwen2.5-0.5B-Instruct", "--tensor-parallel-size", "2"]
			env: [
				{name: "VLLM_LOGGING_LEVEL", value: "INFO"},
				{name: "HF_TOKEN", valueFrom: secretKeyRef: {name: "hf-token", key: "HF_TOKEN"}},
			] @exact()
			ports: [{containerPort: 8000, protocol: "TCP", name: "http"}] @exact()
			resources: {
				requests: {cpu: "4", memory: "16Gi"} @exact()
				limits: {memory: "32Gi", "nvidia.com/gpu": 1} @exact()
			} @exact()
			volumeMounts: [{name: "dshm", mountPath: "/dev/shm"}] @exact()
		}] @exact()
		volumes: [{name: "dshm", emptyDir: {medium: "Memory", sizeLimit: "2Gi"}}] @exact()
	} @exact()
}

"GPUs alone set a limit and no requests": test.#ComponentRender & _g & {
	parameter: gpus: 2
	expect: output: spec: leaderWorkerTemplate: workerTemplate: spec: containers: [{resources: {limits: {"nvidia.com/gpu": 2} @exact()} @exact()}]
}

"a leader that differs gets a template of its own; what it leaves out it takes from the workers": test.#ComponentRender & _g & {
	parameter: {
		size: 4
		args: ["--worker"]
		resources: requests: cpu: "2"
		leader: {args: ["--leader"], env: [{name: "ROLE", value: "leader"}]}
	}
	expect: output: spec: leaderWorkerTemplate: {
		size: 4
		leaderTemplate: spec: containers: [{
			name:  "main"
			image: "vllm/vllm-openai:v0.34.0"
			args: ["--leader"]
			env: [{name: "ROLE", value: "leader"}]
			resources: {requests: {cpu: "2"} @exact()} @exact()
		}]
		workerTemplate: spec: containers: [{args: ["--worker"], env?: _|_}]
	}
}

"a leader image alone changes the image": test.#ComponentRender & _g & {
	parameter: leader: image: "busybox:1.37"
	expect: output: spec: leaderWorkerTemplate: leaderTemplate: spec: containers: [{name: "main", image: "busybox:1.37"}]
}

"no leader template without leader": test.#ComponentRender & _g & {
	expect: output: spec: leaderWorkerTemplate: leaderTemplate?: _|_
}

"startup, restart, restart budget, rollout and subgroups": test.#ComponentRender & _g & {
	parameter: {
		size:             8
		replicas:         3
		startupPolicy:    "LeaderReady"
		restartPolicy:    "RecreateGroupAfterStart"
		maxGroupRestarts: 5
		rollout: {maxUnavailable: "25%", maxSurge: 1, partition: 1}
		subGroup: {size: 4}
	}
	expect: output: spec: {
		replicas:      3
		startupPolicy: "LeaderReady"
		leaderWorkerTemplate: {
			size:             8
			restartPolicy:    "RecreateGroupAfterStart"
			maxGroupRestarts: 5
			subGroupPolicy: {subGroupSize: 4, subGroupPolicyType: "LeaderWorker"} @exact()
		}
		rolloutStrategy: {
			type: "RollingUpdate"
			rollingUpdateConfiguration: {maxUnavailable: "25%", maxSurge: 1, partition: 1} @exact()
		} @exact()
	}
}

"pod placement and pull secrets go on every pod": test.#ComponentRender & _g & {
	parameter: {
		nodeSelector: "nvidia.com/gpu.product": "H100"
		tolerations: [{key: "nvidia.com/gpu", operator: "Exists", effect: "NoSchedule"}]
		serviceAccountName: "serving"
		imagePullSecrets: ["pull"]
		leader: args: ["--leader"]
	}
	expect: output: spec: leaderWorkerTemplate: {
		for t in ["leaderTemplate", "workerTemplate"] {
			(t): spec: {
				nodeSelector: {"nvidia.com/gpu.product": "H100"} @exact()
				tolerations: [{key: "nvidia.com/gpu", operator: "Exists", effect: "NoSchedule"}] @exact()
				serviceAccountName: "serving"
				imagePullSecrets: [{name: "pull"}] @exact()
			}
		}
	}
}

"a leader Service selects the group leaders alone": test.#ComponentRender & _g & {
	parameter: {ports: [{port: 8000}], service: port: 80, service: targetPort: 8000}
	expect: outputs: service: {
		apiVersion: "v1"
		kind:       "Service"
		metadata: name: "llama"
		spec: {
			selector: {
				"leaderworkerset.sigs.k8s.io/name":         "llama"
				"leaderworkerset.sigs.k8s.io/worker-index": "0"
			} @exact()
			ports: [{port: 80, targetPort: 8000, protocol: "TCP"}] @exact()
		} @exact()
	}
}

"a leader Service forwards to its own port by default": test.#ComponentRender & _g & {
	parameter: service: port: 8000
	expect: outputs: service: spec: ports: [{port: 8000, targetPort: 8000}]
}

"subgroups of the workers alone, with the leader excluded": test.#ComponentRender & _g & {
	parameter: {size: 5, subGroup: {size: 2, policy: "LeaderExcluded"}}
	expect: output: spec: leaderWorkerTemplate: subGroupPolicy: {subGroupSize: 2, subGroupPolicyType: "LeaderExcluded"}
}

"subgroups may count the leader as the extra pod": test.#ComponentRender & _g & {
	parameter: {size: 5, subGroup: size: 4}
	expect: output: spec: leaderWorkerTemplate: subGroupPolicy: subGroupSize: 4
}

"refuses a subgroup bigger than the group": test.#ComponentRender & _g & {
	parameter: {size: 2, subGroup: size: 4}
	expect: error: =~"subGroup.size 4 is bigger than the group, size 2"
}

"refuses a subgroup that divides neither the group nor its workers": test.#ComponentRender & _g & {
	parameter: {size: 8, subGroup: size: 3}
	expect: error: =~"subGroup.size 3 divides neither the group size 8 nor the 7 workers"
}

"refuses LeaderExcluded subgroups that don't divide the workers": test.#ComponentRender & _g & {
	parameter: {size: 8, subGroup: {size: 4, policy: "LeaderExcluded"}}
	expect: error: =~"subGroup.size 4 doesn't divide the 7 workers"
}

"refuses a restart budget with restartPolicy None": test.#ComponentRender & _g & {
	parameter: {restartPolicy: "None", maxGroupRestarts: 3}
	expect: error: =~"maxGroupRestarts limits group recreation, which restartPolicy None never does"
}

"refuses a size of zero": test.#ComponentRender & _g & {
	parameter: size: 0
	expect: error: =~"size"
}

// --- health ---

"healthy once every group is ready and the controller has seen this generation": test.#ComponentStatus & _g & {
	parameter: {replicas: 2, size: 4}
	observed: output: {
		metadata: generation: 3
		spec: replicas:       2
		status: {
			observedGeneration: 3
			readyReplicas:      2
			updatedReplicas:    2
			conditions: [{type: "Available", status: "True"}, {type: "Progressing", status: "False"}]
		}
	}
	expect: {
		healthy: true
		message: "2/2 groups ready, 4 pods each"
		details: {replicas: "2", readyReplicas: "2", updatedReplicas: "2", size: "4"} @exact()
	}
}

"not healthy while the controller hasn't seen the change": test.#ComponentStatus & _g & {
	observed: output: {
		metadata: generation: 4
		spec: replicas:       1
		status: {observedGeneration: 3, readyReplicas: 1, conditions: [{type: "Available", status: "True"}]}
	}
	expect: healthy: false
}

"not healthy short of groups, saying what LeaderWorkerSet is doing": test.#ComponentStatus & _g & {
	parameter: replicas: 2
	observed: output: {
		metadata: generation: 1
		spec: replicas:       2
		status: {
			observedGeneration: 1
			readyReplicas:      1
			conditions: [{type: "Progressing", status: "True", message: "Replicas are progressing"}]
		}
	}
	expect: {healthy: false, message: "1/2 groups ready: Replicas are progressing"}
}

"degraded says why": test.#ComponentStatus & _g & {
	observed: output: {
		metadata: generation: 1
		spec: replicas:       1
		status: {
			observedGeneration: 1
			readyReplicas:      0
			conditions: [{type: "Degraded", status: "True", reason: "GroupRestartBudgetExhausted", message: "group 0 exhausted its restart budget"}]
		}
	}
	expect: {healthy: false, message: "0/1 groups ready: group 0 exhausted its restart budget"}
}

"waiting for the controller before it writes a status": test.#ComponentStatus & _g & {
	observed: output: {metadata: generation: 1, spec: replicas: 1}
	expect: {healthy: false, message: "Waiting for the LeaderWorkerSet controller to take it up"}
}

"scaled to zero is healthy": test.#ComponentStatus & _g & {
	parameter: replicas: 0
	observed: output: {metadata: generation: 2, spec: replicas: 0, status: observedGeneration: 2}
	expect: {healthy: true, message: "0/0 groups ready, 2 pods each"}
}

"the details name the leader Service's address": test.#ComponentStatus & _g & {
	parameter: service: port: 8000
	observed: output: {metadata: {generation: 1, namespace: "ml-team"}, spec: replicas: 1, status: {observedGeneration: 1, readyReplicas: 1, conditions: [{type: "Available", status: "True"}]}}
	expect: details: service: "llama.ml-team.svc:8000"
}


"not healthy short of groups even while LeaderWorkerSet still calls it available": test.#ComponentStatus & _g & {
	parameter: replicas: 3
	observed: output: {
		metadata: generation: 1
		spec: replicas:       3
		status: {observedGeneration: 1, readyReplicas: 2, conditions: [{type: "Available", status: "True"}]}
	}
	expect: {healthy: false, message: "2/3 groups ready, 2 pods each"}
}

"not healthy until LeaderWorkerSet says Available": test.#ComponentStatus & _g & {
	observed: output: {
		metadata: generation: 1
		spec: replicas:       1
		status: {observedGeneration: 1, readyReplicas: 1, conditions: [{type: "Available", status: "False"}]}
	}
	expect: healthy: false
}

"a leader that changes only its environment keeps the workers' command and args": test.#ComponentRender & _g & {
	parameter: {
		command: ["sh", "-c"]
		args: ["serve"]
		leader: env: [{name: "ROLE", value: "leader"}]
	}
	expect: output: spec: leaderWorkerTemplate: leaderTemplate: spec: containers: [{
		command: ["sh", "-c"]
		args: ["serve"]
		env: [{name: "ROLE", value: "leader"}]
	}]
}
