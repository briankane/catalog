import "vela/test"

_ms: {
	definition: "../crates/llm-d/v1alpha1/definitions/model-server"
	_minor: *35 | int
	context: {name: "qwen-servers", namespace: "ml", clusterVersion: {major: "1", minor: _minor, gitVersion: "v1.\(_minor).0", platform: "linux/arm64"}}
}

_qwen: huggingFace: id: "Qwen/Qwen2.5-0.5B-Instruct"

// --- the simulator ---

"the simulator is a Deployment of llm-d's inference simulator, labelled into its pool": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", engine: "simulator", servedName: "qwen"}
	expect: {
		output: {
			apiVersion: "apps/v1"
			kind:       "Deployment"
			metadata: {
				labels: {
					"llm-d.ai/pool-member":       "qwen"
					"llm-d.ai/model-server":      "qwen-servers"
					"llm-d.ai/engine":            "simulator"
					"llm-d.ai/inference-serving": "true"
					"llm-d.ai/pool"?:             _|_
				}
				annotations: "llm-d.ai/served-name": "qwen"
			}
			spec: {
				replicas: 1
				selector: matchLabels: {"llm-d.ai/model-server": "qwen-servers"} @exact()
				template: {
					metadata: labels: {
						"llm-d.ai/pool":              "qwen"
						"llm-d.ai/pool-member":       "qwen"
						"llm-d.ai/model-server":      "qwen-servers"
						"llm-d.ai/engine":            "simulator"
						"llm-d.ai/inference-serving": "true"
					} @exact()
					spec: {
						containers: [{
							name:     "modelserver"
							image:    "ghcr.io/llm-d/llm-d-inference-sim:v1.1.0"
							command?: _|_
							args: ["--port=8000", "--model=qwen", "--mode=random", "--time-to-first-token=100ms", "--inter-token-latency=20ms"] @exact()
							env: [] @exact()
							ports: [{name: "modelserver", containerPort: 8000, protocol: "TCP"}] @exact()
							resources: {
								requests: {cpu: "100m", memory: "128Mi"} @exact()
								limits: {memory: "128Mi"} @exact()
							}
							readinessProbe: httpGet: {path: "/health", port: "modelserver"}
							volumeMounts: [] @exact()
						}] @exact()
						initContainers?: _|_
						volumes: [] @exact()
					}
				}
			}
		}
		outputs: "qwen-servers-ingress": kind: "NetworkPolicy"
	}
}

"the simulator answers in echo mode, at the latencies asked for": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", engine: "simulator", simulator: {mode: "echo", timeToFirstToken: "50ms", interTokenLatency: "5ms"}}
	expect: output: spec: template: spec: containers: [{
		args: ["--port=8000", "--model=qwen-servers", "--mode=echo", "--time-to-first-token=50ms", "--inter-token-latency=5ms"] @exact()
	}]
}

"the simulator serves a Hugging Face id under its name, downloading nothing": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", engine: "simulator", model: _qwen}
	expect: output: spec: template: spec: {
		containers: [{args: ["--port=8000", "--model=Qwen/Qwen2.5-0.5B-Instruct", _, _, _] @exact(), volumeMounts: [] @exact()}]
		volumes: [] @exact()
	}
}

"release 1.0.0 runs the 1.0.0 simulator": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", engine: "simulator", release: "1.0.0"}
	expect: output: spec: template: spec: containers: [{image: "ghcr.io/llm-d/llm-d-inference-sim:v1.0.0"}]
}

// --- vLLM ---

"vLLM on a GPU serves a Hugging Face model, its token read from the user's Secret": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", model: huggingFace: {id: "Qwen/Qwen2.5-0.5B-Instruct", revision: "v1", token: secret: "hf"}}
	expect: output: {
		metadata: annotations: "llm-d.ai/served-name": "Qwen/Qwen2.5-0.5B-Instruct"
		spec: template: spec: {
			containers: [{
				image: "docker.io/vllm/vllm-openai:v0.34.0"
				command: ["vllm", "serve"]
				args: [
					"Qwen/Qwen2.5-0.5B-Instruct",
					"--port=8000",
					"--served-model-name=Qwen/Qwen2.5-0.5B-Instruct",
					"--disable-access-log-for-endpoints=/health,/metrics,/v1/models",
					"--tensor-parallel-size=1",
					"--revision=v1",
				] @exact()
				env: [
					{name: "HF_TOKEN", valueFrom: secretKeyRef: {name: "hf", key: "HF_TOKEN"}, value?: _|_},
					{name: "HF_HOME", value: "/cache/huggingface"},
				] @exact()
				resources: {
					requests: {cpu: "4", memory: "16Gi", "nvidia.com/gpu": 1} @exact()
					limits: {memory: "16Gi", "nvidia.com/gpu": 1} @exact()
				}
				startupProbe: {httpGet: {path: "/health", port: "modelserver"}, failureThreshold: 360}
				volumeMounts: [{name: "shm", mountPath: "/dev/shm"}, {name: "cache", mountPath: "/cache"}] @exact()
			}]
			volumes: [
				{name: "shm", emptyDir: {medium: "Memory", sizeLimit: "2Gi"}},
				{name: "cache", emptyDir: sizeLimit: "20Gi"},
			] @exact()
		}
	}
}

"vLLM's settings and more GPUs reach its arguments and requests": test.#ComponentRender & _ms & {
	parameter: {
		pool:  "qwen"
		model: _qwen
		gpus:  4
		vllm: {tensorParallel: 2, maxModelLen: 8192, gpuMemoryUtilization: 0.8, dtype: "bfloat16", extraArgs: ["--enable-prefix-caching"]}
		servedName: "qwen"
		cache: claim: "vllm-cache"
		sharedMemory: "8Gi"
		resources: {cpu: "8", memory: "64Gi"}
		nodeSelector: "nvidia.com/gpu.product": "NVIDIA-L4"
		tolerations: [{key: "nvidia.com/gpu", operator: "Exists", effect: "NoSchedule"}]
		imagePullSecrets: ["mirror"]
	}
	expect: output: spec: template: spec: {
		containers: [{
			args: [
				"Qwen/Qwen2.5-0.5B-Instruct",
				"--port=8000",
				"--served-model-name=qwen",
				"--disable-access-log-for-endpoints=/health,/metrics,/v1/models",
				"--tensor-parallel-size=2",
				"--max-model-len=8192",
				"--gpu-memory-utilization=0.8",
				"--dtype=bfloat16",
				"--enable-prefix-caching",
			] @exact()
			resources: {
				requests: {cpu: "8", memory: "64Gi", "nvidia.com/gpu": 4} @exact()
				limits: {memory: "64Gi", "nvidia.com/gpu": 4} @exact()
			}
		}]
		nodeSelector: "nvidia.com/gpu.product": "NVIDIA-L4"
		tolerations: [{key: "nvidia.com/gpu", operator: "Exists", effect: "NoSchedule"}]
		imagePullSecrets: [{name: "mirror"}]
		volumes: [
			{name: "shm", emptyDir: {medium: "Memory", sizeLimit: "8Gi"}},
			{name: "cache", persistentVolumeClaim: claimName: "vllm-cache"},
		] @exact()
	}
}

"vLLM on CPUs runs vLLM's CPU build, with no GPU and its KV cache in memory": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", engine: "vllm-cpu", model: _qwen}
	expect: output: spec: template: spec: containers: [{
		image: "docker.io/vllm/vllm-openai-cpu:v0.34.0"
		args: ["Qwen/Qwen2.5-0.5B-Instruct", "--port=8000", "--served-model-name=Qwen/Qwen2.5-0.5B-Instruct", "--disable-access-log-for-endpoints=/health,/metrics,/v1/models"] @exact()
		env: [{name: "HF_HOME"}, {name: "VLLM_CPU_KVCACHE_SPACE", value: "2"}] @exact()
		resources: {
			requests: {cpu: "2", memory: "8Gi"} @exact()
			limits: {memory: "8Gi"} @exact()
		}
	}]
}

"release 1.0.0 runs vLLM 0.31.0": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", engine: "vllm-cpu", model: _qwen, release: "1.0.0"}
	expect: output: spec: template: spec: containers: [{image: "docker.io/vllm/vllm-openai-cpu:v0.31.0"}]
}

"image replaces the release's, for a mirror": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", model: _qwen, image: "registry.example.com/vllm/vllm-openai:v0.34.0"}
	expect: output: spec: template: spec: containers: [{image: "registry.example.com/vllm/vllm-openai:v0.34.0"}]
}

"an API key is read from the user's Secret, never written": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", model: _qwen, apiKey: secret: "vllm-key"}
	expect: output: spec: template: spec: containers: [{
		env: [{name: "VLLM_API_KEY", valueFrom: secretKeyRef: {name: "vllm-key", key: "VLLM_API_KEY"}, value?: _|_}, {name: "HF_HOME"}] @exact()
	}]
}

"trustRemoteCode runs with the model named twice": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", model: _qwen, trustRemoteCode: true, trustRemoteCodeFor: "Qwen/Qwen2.5-0.5B-Instruct"}
	expect: output: spec: template: spec: containers: [{args: ["--trust-remote-code"] @contains()}]
}

// --- where the model comes from ---

"a model on a volume claim is mounted read-only and served from its path": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", model: volume: {claim: "models", path: "/qwen2.5"}, servedName: "qwen"}
	expect: output: spec: template: spec: {
		containers: [{
			args: ["/models/qwen2.5", "--port=8000", "--served-model-name=qwen", _, _] @exact()
			env: [{name: "HF_HOME"}] @exact()
			volumeMounts: [{name: "shm"}, {name: "cache"}, {name: "model", mountPath: "/models", readOnly: true}] @exact()
		}]
		volumes: [{name: "shm"}, {name: "cache"}, {name: "model", persistentVolumeClaim: {claimName: "models", readOnly: true}}] @exact()
	}
}

"a model in an OCI image is mounted as an image volume on Kubernetes 1.35": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", model: image: {reference: "registry.example.com/models/qwen:2.5-0.5b"}}
	expect: output: spec: template: spec: {
		containers: [{args: ["/models", "--port=8000", "--served-model-name=qwen-servers", _, _] @exact()}]
		volumes: [{name: "shm"}, {name: "cache"}, {name: "model", image: {reference: "registry.example.com/models/qwen:2.5-0.5b", pullPolicy: "IfNotPresent"}}] @exact()
	}
}

"a model in an OCI image is refused before Kubernetes 1.35, saying why": test.#ComponentRender & _ms & {
	_minor: 34
	parameter: {pool: "qwen", model: image: reference: "registry.example.com/models/qwen:2.5-0.5b"}
	expect: error: =~"model.image mounts an OCI image as a volume, which needs Kubernetes 1.35 or later .* this cluster runs 1.34"
}

// --- across nodes ---

"nodes above 1 make each replica a LeaderWorkerSet group, the leader alone the pool's endpoint": test.#ComponentRender & _ms & {
	parameter: {pool: "big", model: _qwen, gpus: 8, nodes: 2, replicas: 2}
	expect: output: {
		apiVersion: "leaderworkerset.x-k8s.io/v1"
		kind:       "LeaderWorkerSet"
		spec: {
			replicas: 2
			leaderWorkerTemplate: {
				size: 2
				leaderTemplate: {
					metadata: labels: {"llm-d.ai/pool": "big", "llm-d.ai/model-server": "qwen-servers"}
					spec: containers: [{
						args: [
							"Qwen/Qwen2.5-0.5B-Instruct", "--port=8000", _, _,
							"--tensor-parallel-size=8",
							"--pipeline-parallel-size=2",
							"--distributed-executor-backend=mp",
							"--nnodes=$(LWS_GROUP_SIZE)",
							"--master-addr=$(LWS_LEADER_ADDRESS)",
							"--node-rank=0",
						] @exact()
						readinessProbe: _
						resources: requests: "nvidia.com/gpu": 8
					}]
				}
				workerTemplate: {
					metadata: labels: "llm-d.ai/pool"?: _|_
					spec: containers: [{
						args: [
							"Qwen/Qwen2.5-0.5B-Instruct", "--port=8000", _, _,
							"--tensor-parallel-size=8",
							"--pipeline-parallel-size=2",
							"--distributed-executor-backend=mp",
							"--nnodes=$(LWS_GROUP_SIZE)",
							"--master-addr=$(LWS_LEADER_ADDRESS)",
							"--node-rank=$(LWS_WORKER_INDEX)",
							"--headless",
						] @exact()
						readinessProbe?: _|_
						startupProbe?:   _|_
					}]
				}
			}
		}
	}
}

// --- prefill and decode ---

"disaggregation splits the servers into a DisaggregatedSet's prefill and decode roles, the decode behind llm-d's routing sidecar": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", model: _qwen, disaggregation: {prefill: replicas: 2, decode: {replicas: 1, gpus: 2}}}
	expect: output: {
		apiVersion: "disaggregatedset.x-k8s.io/v1"
		kind:       "DisaggregatedSet"
		spec: {
			slices: 1
			roles: [{
				name: "prefill"
				spec: {
					replicas: 2
					leaderWorkerTemplate: {
						size: 1
						workerTemplate: {
							metadata: labels: {"llm-d.ai/pool": "qwen", "llm-d.ai/role": "prefill"}
							spec: {
								initContainers?: _|_
								containers: [{
									args: ["Qwen/Qwen2.5-0.5B-Instruct", "--port=8000", _, _, "--tensor-parallel-size=1", #"--kv-transfer-config={"kv_connector":"NixlConnector","kv_role":"kv_producer","kv_buffer_device":"cuda"}"#] @exact()
									env: [{name: "HF_HOME"}, {name: "VLLM_NIXL_SIDE_CHANNEL_HOST", valueFrom: fieldRef: fieldPath: "status.podIP"}] @exact()
									ports: [{name: "modelserver", containerPort: 8000}, {name: "nixl", containerPort: 5600}] @exact()
									resources: requests: "nvidia.com/gpu": 1
								}]
							}
						}
					}
				}
			}, {
				name: "decode"
				spec: {
					replicas: 1
					leaderWorkerTemplate: workerTemplate: {
						metadata: labels: {"llm-d.ai/pool": "qwen", "llm-d.ai/role": "decode"}
						spec: {
							initContainers: [{
								name:          "routing-proxy"
								image:         "ghcr.io/llm-d/llm-d-router-disagg-sidecar:v1.1.0"
								restartPolicy: "Always"
								args: ["--port=8000", "--model-server-port=8200", "--kv-connector=nixlv2", "--secure-serving=false"] @exact()
								ports: [{containerPort: 8000}]
							}] @exact()
							containers: [{
								args: ["Qwen/Qwen2.5-0.5B-Instruct", "--port=8200", _, _, "--tensor-parallel-size=1", #"--kv-transfer-config={"kv_connector":"NixlConnector","kv_role":"kv_consumer","kv_buffer_device":"cuda"}"#] @exact()
								env: [{name: "HF_HOME"}, {name: "VLLM_NIXL_SIDE_CHANNEL_HOST"}, {name: "VLLM_HTTP_TIMEOUT_KEEP_ALIVE", value: "120"}] @exact()
								ports: [{name: "modelserver", containerPort: 8200}, {name: "nixl", containerPort: 5600}] @exact()
								resources: requests: "nvidia.com/gpu": 2
							}]
						}
					}
				}
			}] @exact()
		}
	}
}

"the simulator splits too, for trying prefill/decode scheduling without GPUs": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", engine: "simulator", disaggregation: {prefill: {}, decode: {}}}
	expect: output: spec: roles: [{
		name: "prefill"
		spec: leaderWorkerTemplate: workerTemplate: spec: containers: [{args: ["--port=8000", _, _, _, _] @exact(), env: [] @exact()}]
	}, {
		name: "decode"
		spec: leaderWorkerTemplate: workerTemplate: spec: {
			initContainers: [{name: "routing-proxy"}]
			containers: [{args: ["--port=8200", _, _, _, _, "--kv-cache-transfer-latency=100ms"] @exact(), ports: [{containerPort: 8200}] @exact()}]
		}
	}]
}

// --- the NetworkPolicy ---

"the model servers take requests from their pool's endpoint picker alone, and each other's traffic": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", engine: "simulator"}
	expect: outputs: "qwen-servers-ingress": {
		apiVersion: "networking.k8s.io/v1"
		kind:       "NetworkPolicy"
		metadata: name: "qwen-servers-model-server"
		spec: {
			podSelector: matchLabels: {"llm-d.ai/model-server": "qwen-servers"} @exact()
			policyTypes: ["Ingress"]
			ingress: [{
				from: [{podSelector: matchLabels: {"llm-d-router-gateway": "qwen-epp"} @exact()}] @exact()
				ports: [{port: 8000, protocol: "TCP"}] @exact()
			}, {
				from: [{podSelector: matchLabels: {"llm-d.ai/pool-member": "qwen"} @exact()}] @exact()
			}] @exact()
		}
	}
}

"in gateway mode the Gateway's namespace reaches them too, and with disaggregation the decode port": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", engine: "simulator", gatewayNamespace: "envoy-gateway-system", disaggregation: {prefill: {}, decode: {}}}
	expect: outputs: "qwen-servers-ingress": spec: ingress: [{
		from: [{podSelector: _}, {namespaceSelector: matchLabels: {"kubernetes.io/metadata.name": "envoy-gateway-system"} @exact()}] @exact()
		ports: [{port: 8000}, {port: 8200}] @exact()
	}, _]
}

// --- refusals ---

"gpus on the simulator is refused": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", engine: "simulator", gpus: 1}
	expect: error: =~"gpus is for engine vllm: simulator runs no GPU"
}

"gpus on vllm-cpu is refused": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", engine: "vllm-cpu", model: _qwen, gpus: 1}
	expect: error: =~"gpus is for engine vllm: vllm-cpu runs no GPU"
}

"tensor parallelism over more GPUs than a pod has is refused": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", model: _qwen, gpus: 2, vllm: tensorParallel: 4}
	expect: error: =~"vllm.tensorParallel 4 is above gpus 2"
}

"vLLM with no model is refused": test.#ComponentRender & _ms & {
	parameter: pool: "qwen"
	expect: error: =~"model is required for engine vllm"
}

"two model sources are refused": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", model: {huggingFace: id: "Qwen/Qwen2.5-0.5B-Instruct", volume: claim: "models"}}
	expect: error: =~"model takes one of huggingFace, volume and image"
}

"a Hugging Face id that isn't owner/name is refused": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", model: huggingFace: id: "qwen"}
	expect: error: =~"id"
}

"trustRemoteCode without the model named again is refused": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", model: _qwen, trustRemoteCode: true}
	expect: error: =~"trustRemoteCode runs Python from the model's repository in the pod: name the model again in trustRemoteCodeFor"
}

"trustRemoteCode naming another model is refused": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", model: _qwen, trustRemoteCode: true, trustRemoteCodeFor: "Qwen/Qwen3-8B"}
	expect: error: =~"trustRemoteCodeFor names Qwen/Qwen3-8B, but the model is Qwen/Qwen2.5-0.5B-Instruct"
}

"trustRemoteCodeFor with trustRemoteCode off is refused": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", model: _qwen, trustRemoteCodeFor: "Qwen/Qwen2.5-0.5B-Instruct"}
	expect: error: =~"trustRemoteCodeFor is set, but trustRemoteCode is off"
}

"vLLM settings on the simulator are refused": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", engine: "simulator", vllm: maxModelLen: 4096}
	expect: error: =~"vllm settings are for engines vllm and vllm-cpu"
}

"simulator settings on vLLM are refused": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", model: _qwen, simulator: mode: "echo"}
	expect: error: =~"simulator settings are for engine simulator"
}

"disaggregation on CPUs is refused": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", engine: "vllm-cpu", model: _qwen, disaggregation: {prefill: {}, decode: {}}}
	expect: error: =~"disaggregation hands the KV cache from prefill to decode over NIXL between GPUs"
}

"replicas beside disaggregation is refused": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", model: _qwen, replicas: 3, disaggregation: {prefill: {}, decode: {}}}
	expect: error: =~"set the replicas of each role in disaggregation.prefill and disaggregation.decode"
}

"a pool name that isn't a DNS label is refused": test.#ComponentRender & _ms & {
	parameter: {pool: "Qwen_Pool", engine: "simulator"}
	expect: error: =~"pool"
}

// --- status ---

"healthy once every replica is ready, saying what it serves": test.#ComponentStatus & _ms & {
	parameter: {pool: "qwen", engine: "simulator", servedName: "qwen"}
	observed: output: {
		metadata: {generation: 2, labels: {"llm-d.ai/pool-member": "qwen", "llm-d.ai/engine": "simulator"}, annotations: "llm-d.ai/served-name": "qwen"}
		spec: replicas: 2
		status: {observedGeneration: 2, readyReplicas: 2}
	}
	expect: {
		healthy: true
		message: "2/2 ready, serving qwen"
		details: {pool: "qwen", engine: "simulator", servedName: "qwen", kind: "Deployment"}
	}
}

"not healthy while a replica isn't ready, naming why": test.#ComponentStatus & _ms & {
	parameter: {pool: "qwen", model: _qwen}
	observed: output: {
		metadata: generation: 1
		spec: replicas: 1
		status: {observedGeneration: 1, readyReplicas: 0, conditions: [{type: "Available", status: "False", message: "Deployment does not have minimum availability."}]}
	}
	expect: {healthy: false, message: "0/1 ready: Deployment does not have minimum availability."}
}

"a DisaggregatedSet is healthy once both roles are ready": test.#ComponentStatus & _ms & {
	parameter: {pool: "qwen", engine: "simulator", disaggregation: {prefill: replicas: 2, decode: {}}}
	observed: output: {
		metadata: {generation: 1, annotations: "llm-d.ai/served-name": "qwen-servers"}
		status: {observedGeneration: 1, roleStatuses: [{name: "prefill", readyReplicas: 2, desiredReplicas: 2}, {name: "decode", readyReplicas: 1, desiredReplicas: 1}]}
	}
	expect: {healthy: true, message: "prefill 2/2, decode 1/1 ready, serving qwen-servers"}
}

"a DisaggregatedSet with a role short is not healthy": test.#ComponentStatus & _ms & {
	parameter: {pool: "qwen", engine: "simulator", disaggregation: {prefill: replicas: 2, decode: {}}}
	observed: output: status: roleStatuses: [{name: "prefill", readyReplicas: 1, desiredReplicas: 2}, {name: "decode", readyReplicas: 1, desiredReplicas: 1}]
	expect: {healthy: false, message: "prefill 1/2, decode 1/1 ready, serving qwen-servers"}
}

"a model server under a Kueue queue is never healthy, saying to take the label off": test.#ComponentStatus & _ms & {
	parameter: {pool: "qwen", engine: "simulator"}
	observed: output: {
		metadata: {generation: 1, labels: "kueue.x-k8s.io/queue-name": "team-a"}
		spec: replicas: 1
		status: {observedGeneration: 1, readyReplicas: 1}
	}
	expect: {healthy: false, message: =~"^Kueue's queue-name label is on this model server, so Kueue may hold or evict it mid-traffic"}
}

"release 1.0.0 runs vLLM 0.31.0 on GPUs too, and its routing sidecar": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", model: _qwen, release: "1.0.0", disaggregation: {prefill: {}, decode: {}}}
	expect: output: spec: roles: [{
		spec: leaderWorkerTemplate: workerTemplate: spec: containers: [{image: "docker.io/vllm/vllm-openai:v0.31.0"}]
	}, {
		spec: leaderWorkerTemplate: workerTemplate: spec: initContainers: [{image: "ghcr.io/llm-d/llm-d-router-disagg-sidecar:v1.0.0"}]
	}]
}

"a LeaderWorkerSet done rolling out is healthy, though LWS reports Progressing False": test.#ComponentStatus & _ms & {
	parameter: {pool: "big", engine: "simulator", servedName: "big-model", nodes: 3, replicas: 2}
	observed: output: {
		metadata: {generation: 1, annotations: "llm-d.ai/served-name": "big-model"}
		spec: replicas: 2
		status: {observedGeneration: 1, readyReplicas: 2, conditions: [
			{type: "Progressing", status: "False", message: "Replicas are progressing"},
			{type: "Degraded", status: "False", message: "No replica has exhausted its restart budget"},
			{type: "Available", status: "True", message: "All replicas are ready"},
		]}
	}
	expect: {healthy: true, message: "2/2 ready, serving big-model", details: kind: "LeaderWorkerSet"}
}

"a degraded LeaderWorkerSet says why": test.#ComponentStatus & _ms & {
	parameter: {pool: "big", engine: "simulator", nodes: 3, replicas: 2}
	observed: output: {
		metadata: generation: 1
		spec: replicas: 2
		status: {observedGeneration: 1, readyReplicas: 1, conditions: [
			{type: "Progressing", status: "True", message: "Replicas are progressing"},
			{type: "Degraded", status: "True", message: "Replica 1 has exhausted its restart budget"},
		]}
	}
	expect: {healthy: false, message: "1/2 ready: Replica 1 has exhausted its restart budget"}
}
