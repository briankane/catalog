import "strings"

"model-server": {
	type:        "component"
	description: "A pool's model servers: vLLM on NVIDIA GPUs or CPUs, or llm-d's simulator, on one node each, across several through a LeaderWorkerSet, or split into prefill and decode through a DisaggregatedSet."
	attributes: {
		// A Deployment, a LeaderWorkerSet or a DisaggregatedSet, by shape.
		workload: type: "autodetects.core.oam.dev"
		status: {
			healthPolicy: #"""
				_labels: *context.output.metadata.labels | {}
				_queued: _labels["kueue.x-k8s.io/queue-name"] != _|_
				_kind: context.output.kind
				_want: [
					if _kind == "DisaggregatedSet" {len(*context.output.spec.roles | [])},
					*context.output.spec.replicas | 1,
				][0]
				_ready: [
					if _kind == "DisaggregatedSet" {len([for r in *context.output.status.roleStatuses | [] if (*r.readyReplicas | 0) >= (*r.desiredReplicas | 1) {r}])},
					*context.output.status.readyReplicas | 0,
				][0]
				isHealth: !_queued && _ready >= _want && (*context.output.status.observedGeneration | 0) >= (*context.output.metadata.generation | 0)
				"""#
			customStatus: #"""
				_labels: *context.output.metadata.labels | {}
				_served: *context.output.metadata.annotations["llm-d.ai/served-name"] | context.name
				_kind: context.output.kind
				// A Deployment's Progressing False is a missed deadline; a LeaderWorkerSet reports Progressing False once it has
				// rolled out, and Degraded True when a group has used up its restarts.
				_conditions: *context.output.status.conditions | []
				_failing: [
					for c in _conditions if c.message != _|_ if _kind == "LeaderWorkerSet" if c.type == "Degraded" && c.status == "True" {c.message},
					for c in _conditions if c.message != _|_ if c.status == "False" if c.type == "Available" || (_kind != "LeaderWorkerSet" && (c.type == "Progressing" || c.type == "ReplicaFailure")) {c.message},
				]
				message: [
					if _labels["kueue.x-k8s.io/queue-name"] != _|_ {"Kueue's queue-name label is on this model server, so Kueue may hold or evict it mid-traffic: a model server isn't a job. Remove the kueue/v1alpha1/queued trait or the label"},
					if _kind == "DisaggregatedSet" {
						let R = *context.output.status.roleStatuses | []
						let P = [for r in R if r.name == "prefill" {"\(*r.readyReplicas | 0)/\(*r.desiredReplicas | 0)"}, "0/0"][0]
						let D = [for r in R if r.name == "decode" {"\(*r.readyReplicas | 0)/\(*r.desiredReplicas | 0)"}, "0/0"][0]
						"prefill \(P), decode \(D) ready, serving \(_served)"
					},
					if len(_failing) > 0 {"\(*context.output.status.readyReplicas | 0)/\(*context.output.spec.replicas | 1) ready: \(_failing[0])"},
					"\(*context.output.status.readyReplicas | 0)/\(*context.output.spec.replicas | 1) ready, serving \(_served)",
				][0]
				"""#
			details: #"""
				_labels: *context.output.metadata.labels | {}
				pool: *_labels["llm-d.ai/pool-member"] | ""
				engine: *_labels["llm-d.ai/engine"] | ""
				servedName: *context.output.metadata.annotations["llm-d.ai/served-name"] | ""
				kind: context.output.kind
				"""#
		}
	}
}

template: {
	// What each llm-d release pins.
	_images: {
		"1.1.0": {vllm: "docker.io/vllm/vllm-openai:v0.34.0", "vllm-cpu": "docker.io/vllm/vllm-openai-cpu:v0.34.0", simulator: "ghcr.io/llm-d/llm-d-inference-sim:v1.1.0", sidecar: "ghcr.io/llm-d/llm-d-router-disagg-sidecar:v1.1.0"}
		"1.0.0": {vllm: "docker.io/vllm/vllm-openai:v0.31.0", "vllm-cpu": "docker.io/vllm/vllm-openai-cpu:v0.31.0", simulator: "ghcr.io/llm-d/llm-d-inference-sim:v1.0.0", sidecar: "ghcr.io/llm-d/llm-d-router-disagg-sidecar:v1.0.0"}
	}
	_pins: _images[parameter.release]
	_image: [if parameter.image != _|_ {parameter.image}, _pins[parameter.engine]][0]
	_vllm: parameter.engine != "simulator"
	_gpu:  parameter.engine == "vllm"
	_gpus: [if parameter.gpus != _|_ {parameter.gpus}, 1][0]
	_split: parameter.disaggregation != _|_
	_multi: parameter.nodes > 1

	_hf:       parameter.model != _|_ && parameter.model.huggingFace != _|_
	_claim:    parameter.model != _|_ && parameter.model.volume != _|_
	_ociImage: parameter.model != _|_ && parameter.model.image != _|_
	_sources: len([if _hf {1}, if _claim {1}, if _ociImage {1}])
	// Where vLLM loads the model from: a Hugging Face id, or the mounted volume.
	_modelDir: [
		if _claim if parameter.model.volume.path != "" {"/models/\(strings.TrimPrefix(parameter.model.volume.path, "/"))"},
		if _ociImage if parameter.model.image.path != "" {"/models/\(strings.TrimPrefix(parameter.model.image.path, "/"))"},
		"/models",
	][0]
	_model: [if _hf {parameter.model.huggingFace.id}, if _claim || _ociImage {_modelDir}, context.name][0]
	_served: [if parameter.servedName != _|_ {parameter.servedName}, if _hf {parameter.model.huggingFace.id}, context.name][0]
	_tp: [if parameter.vllm != _|_ if parameter.vllm.tensorParallel != _|_ {parameter.vllm.tensorParallel}, _gpus][0]

	_minor: *context.clusterVersion.minor | 0

	errs: [
		if parameter.engine != "vllm" if parameter.gpus != _|_ {
			"gpus is for engine vllm: \(parameter.engine) runs no GPU"
		},
		if parameter.engine == "simulator" if parameter.vllm != _|_ {
			"vllm settings are for engines vllm and vllm-cpu, not the simulator"
		},
		if parameter.engine != "simulator" if parameter.simulator != _|_ {
			"simulator settings are for engine simulator"
		},
		if _vllm if _sources == 0 {
			"model is required for engine \(parameter.engine): a Hugging Face id, a volume claim or an image"
		},
		if _sources > 1 {
			"model takes one of huggingFace, volume and image"
		},
		if _gpu if _tp > _gpus {
			"vllm.tensorParallel \(_tp) is above gpus \(_gpus): each pod splits the model over the GPUs it has"
		},
		if parameter.trustRemoteCode if parameter.trustRemoteCodeFor == _|_ {
			"trustRemoteCode runs Python from the model's repository in the pod: name the model again in trustRemoteCodeFor to mean it"
		},
		if parameter.trustRemoteCode if parameter.trustRemoteCodeFor != _|_ if parameter.trustRemoteCodeFor != _model {
			"trustRemoteCodeFor names \(parameter.trustRemoteCodeFor), but the model is \(_model)"
		},
		if !parameter.trustRemoteCode if parameter.trustRemoteCodeFor != _|_ {
			"trustRemoteCodeFor is set, but trustRemoteCode is off"
		},
		if _split if parameter.engine == "vllm-cpu" {
			"disaggregation hands the KV cache from prefill to decode over NIXL between GPUs: use engine vllm, or the simulator"
		},
		if _split if parameter.replicas != 1 {
			"with disaggregation, set the replicas of each role in disaggregation.prefill and disaggregation.decode, not replicas"
		},
		if _ociImage if _minor > 0 if _minor < 35 {
			"model.image mounts an OCI image as a volume, which needs Kubernetes 1.35 or later (the ImageVolume feature, on by default from 1.35) and containerd 2.1 or later: this cluster runs 1.\(_minor). Use a Hugging Face id or a volume claim"
		},
	]

	_labels: {
		"llm-d.ai/pool-member":       parameter.pool
		"llm-d.ai/model-server":      context.name
		"llm-d.ai/engine":            parameter.engine
		"llm-d.ai/inference-serving": "true"
	}
	// Only a pool's serving pods (a group's leader across nodes) are its endpoints.
	_endpoint: {"llm-d.ai/pool": parameter.pool}

	// _container is the model server for a role (prefill, decode or none) and a rank (leader or worker).
	#Container: {
		role:   "none" | "prefill" | "decode"
		worker: *false | bool
		let Port = [if role == "decode" {8200}, 8000][0]
		let Leader = !worker
		out: {
			name:  "modelserver"
			image: _image
			if _vllm {
				command: ["vllm", "serve"]
				args: [
					_model,
					"--port=\(Port)",
					"--served-model-name=\(_served)",
					"--disable-access-log-for-endpoints=/health,/metrics,/v1/models",
					if _gpu {"--tensor-parallel-size=\(_tp)"},
					if _hf if parameter.model.huggingFace.revision != _|_ {"--revision=\(parameter.model.huggingFace.revision)"},
					if parameter.vllm != _|_ if parameter.vllm.maxModelLen != _|_ {"--max-model-len=\(parameter.vllm.maxModelLen)"},
					if parameter.vllm != _|_ if parameter.vllm.gpuMemoryUtilization != _|_ {"--gpu-memory-utilization=\(parameter.vllm.gpuMemoryUtilization)"},
					if parameter.vllm != _|_ if parameter.vllm.dtype != _|_ {"--dtype=\(parameter.vllm.dtype)"},
					if parameter.trustRemoteCode {"--trust-remote-code"},
					if _multi {"--pipeline-parallel-size=\(parameter.nodes)"},
					if _multi {"--distributed-executor-backend=mp"},
					if _multi {"--nnodes=$(LWS_GROUP_SIZE)"},
					if _multi {"--master-addr=$(LWS_LEADER_ADDRESS)"},
					if _multi if Leader {"--node-rank=0"},
					if _multi if worker {"--node-rank=$(LWS_WORKER_INDEX)"},
					if _multi if worker {"--headless"},
					if role == "prefill" {"--kv-transfer-config={\"kv_connector\":\"NixlConnector\",\"kv_role\":\"kv_producer\",\"kv_buffer_device\":\"cuda\"}"},
					if role == "decode" {"--kv-transfer-config={\"kv_connector\":\"NixlConnector\",\"kv_role\":\"kv_consumer\",\"kv_buffer_device\":\"cuda\"}"},
					if parameter.vllm != _|_ if parameter.vllm.extraArgs != _|_ for a in parameter.vllm.extraArgs {a},
				]
			}
			if !_vllm {
				let S = [if parameter.simulator != _|_ {parameter.simulator}, {}][0] & {
					mode:              *"random" | _
					timeToFirstToken:  *"100ms" | _
					interTokenLatency: *"20ms" | _
				}
				args: [
					"--port=\(Port)",
					"--model=\(_served)",
					"--mode=\(S.mode)",
					"--time-to-first-token=\(S.timeToFirstToken)",
					"--inter-token-latency=\(S.interTokenLatency)",
					if role == "decode" {"--kv-cache-transfer-latency=\(S.timeToFirstToken)"},
				]
			}
			env: [
				if _hf if parameter.model.huggingFace.token != _|_ {
					name: "HF_TOKEN"
					valueFrom: secretKeyRef: {name: parameter.model.huggingFace.token.secret, key: parameter.model.huggingFace.token.key}
				},
				if parameter.apiKey != _|_ {
					name: "VLLM_API_KEY"
					valueFrom: secretKeyRef: {name: parameter.apiKey.secret, key: parameter.apiKey.key}
				},
				if _vllm {{name: "HF_HOME", value: "/cache/huggingface"}},
				if parameter.engine == "vllm-cpu" {{name: "VLLM_CPU_KVCACHE_SPACE", value: "\([if parameter.vllm != _|_ {parameter.vllm.cpuKVCacheGiB}, 2][0])"}},
				if role != "none" if _vllm {{name: "VLLM_NIXL_SIDE_CHANNEL_HOST", valueFrom: fieldRef: fieldPath: "status.podIP"}},
				// llm-d's routing sidecar keeps connections for 90s, longer than vLLM's default keep-alive.
				if role == "decode" if _vllm {{name: "VLLM_HTTP_TIMEOUT_KEEP_ALIVE", value: "120"}},
			]
			ports: [
				{name: "modelserver", containerPort: Port, protocol: "TCP"},
				if role != "none" if _vllm {{name: "nixl", containerPort: 5600, protocol: "TCP"}},
			]
			resources: {
				let R = [if parameter.resources != _|_ {parameter.resources}, {}][0]
				let Defaults = {
					vllm: {cpu: "4", memory: "16Gi"}
					"vllm-cpu": {cpu: "2", memory: "8Gi"}
					simulator: {cpu: "100m", memory: "128Mi"}
				}[parameter.engine]
				let G = [
					if role == "prefill" if parameter.disaggregation.prefill.gpus != _|_ {parameter.disaggregation.prefill.gpus},
					if role == "decode" if parameter.disaggregation.decode.gpus != _|_ {parameter.disaggregation.decode.gpus},
					_gpus,
				][0]
				requests: {
					cpu: [if R.cpu != _|_ {R.cpu}, Defaults.cpu][0]
					memory: [if R.memory != _|_ {R.memory}, Defaults.memory][0]
					if _gpu {"nvidia.com/gpu": G}
				}
				limits: {
					memory: [if R.memory != _|_ {R.memory}, Defaults.memory][0]
					if _gpu {"nvidia.com/gpu": G}
				}
			}
			// The leader serves; a worker answers no requests, so it has no probes.
			if Leader {
				startupProbe: {httpGet: {path: "/health", port: "modelserver"}, periodSeconds: 10, timeoutSeconds: 5, failureThreshold: 360}
				livenessProbe: {httpGet: {path: "/health", port: "modelserver"}, periodSeconds: 10, timeoutSeconds: 5, failureThreshold: 3}
				readinessProbe: {httpGet: {path: "/health", port: "modelserver"}, periodSeconds: 5, timeoutSeconds: 2, failureThreshold: 3}
			}
			volumeMounts: [
				if _vllm {{name: "shm", mountPath: "/dev/shm"}},
				if _vllm {{name: "cache", mountPath: "/cache"}},
				if _claim || _ociImage {{name: "model", mountPath: "/models", readOnly: true}},
			]
		}
	}

	// _pod is a pod template for a role and a rank.
	#Pod: {
		role:   "none" | "prefill" | "decode"
		worker: *false | bool
		let C = #Container & {"role": role, "worker": worker}
		out: {
			metadata: labels: {
				_labels
				if !worker {_endpoint}
				if role != "none" {"llm-d.ai/role": role}
			}
			spec: {
				if role == "decode" {
					// The routing sidecar takes the pool's requests on 8000 and runs each one's prefill on a prefill pod
					// first. A native sidecar, so it starts before the model server and stops after it.
					initContainers: [{
						name:          "routing-proxy"
						image:         _pins.sidecar
						restartPolicy: "Always"
						args: ["--port=8000", "--model-server-port=8200", "--kv-connector=nixlv2", "--secure-serving=false"]
						ports: [{name: "sidecar", containerPort: 8000, protocol: "TCP"}]
						securityContext: {allowPrivilegeEscalation: false, runAsNonRoot: true}
					}]
				}
				containers: [C.out]
				if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
				if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
				if parameter.imagePullSecrets != _|_ {imagePullSecrets: [for s in parameter.imagePullSecrets {name: s}]}
				volumes: [
					if _vllm {{name: "shm", emptyDir: {medium: "Memory", sizeLimit: parameter.sharedMemory}}},
					if _vllm if parameter.cache.claim == _|_ {{name: "cache", emptyDir: sizeLimit: parameter.cache.size}},
					if _vllm if parameter.cache.claim != _|_ {{name: "cache", persistentVolumeClaim: claimName: parameter.cache.claim}},
					if _claim {{name: "model", persistentVolumeClaim: {claimName: parameter.model.volume.claim, readOnly: true}}},
					if _ociImage {{name: "model", image: {reference: parameter.model.image.reference, pullPolicy: parameter.model.image.pullPolicy}}},
				]
			}
		}
	}

	// _group is a LeaderWorkerSet's group: one pod, or a leader and workers across nodes.
	#Group: {
		role: "none" | "prefill" | "decode"
		out: {
			size: parameter.nodes
			if _multi {
				leaderTemplate: (#Pod & {"role": role}).out
				workerTemplate: (#Pod & {"role": role, worker: true}).out
			}
			if !_multi {
				workerTemplate: (#Pod & {"role": role}).out
			}
		}
	}

	_selector: {"llm-d.ai/model-server": context.name}

	if !_split && !_multi {
		output: {
			apiVersion: "apps/v1"
			kind:       "Deployment"
			metadata: {labels: _labels, annotations: "llm-d.ai/served-name": _served}
			spec: {
				replicas: parameter.replicas
				selector: matchLabels: _selector
				template: (#Pod & {role: "none"}).out
			}
		}
	}
	if !_split && _multi {
		output: {
			apiVersion: "leaderworkerset.x-k8s.io/v1"
			kind:       "LeaderWorkerSet"
			metadata: {labels: _labels, annotations: "llm-d.ai/served-name": _served}
			spec: {
				replicas: parameter.replicas
				leaderWorkerTemplate: (#Group & {role: "none"}).out
			}
		}
	}
	if _split {
		output: {
			apiVersion: "disaggregatedset.x-k8s.io/v1"
			kind:       "DisaggregatedSet"
			metadata: {labels: _labels, annotations: "llm-d.ai/served-name": _served}
			spec: {
				slices: 1
				roles: [for r in ["prefill", "decode"] {
					name: r
					spec: {
						replicas: parameter.disaggregation[r].replicas
						leaderWorkerTemplate: (#Group & {role: r}).out
					}
				}]
			}
		}
	}

	// Port 8000 (and the decode model server's 8200) takes requests from the pool's router alone, and from the
	// Gateway's namespace in gateway mode; the pool's own pods reach each other on any port, for the KV cache handed
	// from prefill to decode and the ranks of a group across nodes.
	outputs: "\(context.name)-ingress": {
		apiVersion: "networking.k8s.io/v1"
		kind:       "NetworkPolicy"
		metadata: name: "\(context.name)-model-server"
		spec: {
			podSelector: matchLabels: _selector
			policyTypes: ["Ingress"]
			ingress: [{
				from: [
					{podSelector: matchLabels: "llm-d-router-gateway": "\(parameter.pool)-epp"},
					if parameter.gatewayNamespace != _|_ {{namespaceSelector: matchLabels: "kubernetes.io/metadata.name": parameter.gatewayNamespace}},
				]
				ports: [{port: 8000, protocol: "TCP"}, if _split {{port: 8200, protocol: "TCP"}}]
			}, {
				from: [{podSelector: matchLabels: "llm-d.ai/pool-member": parameter.pool}]
			}]
		}
	}

	parameter: {
		// +usage=Pool these model servers serve, the name of its inference-pool component: the pool's router sends requests only to model servers of its pool
		// +ui:label=Pool
		// +ui:placeholder=qwen
		pool: =~"^[a-z0-9]([-a-z0-9]{0,38}[a-z0-9])?$"
		// +usage=llm-d release whose images to run: 1.1.0 pins vLLM 0.34.0 and llm-d's simulator and routing sidecar 1.1.0; 1.0.0 pins vLLM 0.31.0 and 1.0.0. Keep it the same as the addon's version and the pool's
		// +ui:advanced
		// +ui:label=llm-d Release
		release: *"1.1.0" | "1.0.0"
		// +usage=What serves the model: vllm on NVIDIA GPUs; vllm-cpu, vLLM's CPU build, for small models without a GPU; or simulator, llm-d's inference simulator, which answers in vLLM's API and metrics without a model, for trying the router out
		// +ui:label=Engine
		// +ui:optionLabel=vllm:vLLM on NVIDIA GPUs
		// +ui:optionLabel=vllm-cpu:vLLM on CPUs
		// +ui:optionLabel=simulator:Simulator, no model
		engine: *"vllm" | "vllm-cpu" | "simulator"
		// +usage=GPUs per pod, for engine vllm. Default: 1
		// +ui:label=GPUs
		// +ui:showWhen=engine == "vllm"
		gpus?: int & >=1 & <=16
		// +usage=Model servers (or groups, with nodes above 1) in the pool. Default: 1
		// +ui:label=Replicas
		replicas: *1 | int & >=0
		// +usage=Nodes each model server spans, for a model too big for one node: above 1, each replica is a LeaderWorkerSet group of that many pods, with vLLM's pipeline parallelism across them and tensor parallelism over each pod's GPUs. Needs the leaderworkerset addon. Default: 1
		// +ui:advanced
		// +ui:label=Nodes
		nodes: *1 | int & >=1 & <=16
		// +usage=Split prompt processing (prefill) from token generation (decode) into two roles of a DisaggregatedSet, with llm-d's routing sidecar in front of each decode pod and the KV cache handed over by NIXL. Set the pool's scheduling to prefill-decode. Needs the leaderworkerset addon
		// +ui:advanced
		// +ui:label=Prefill/Decode
		disaggregation?: {
			// +usage=Prefill pods (or groups, with nodes above 1)
			// +ui:label=Prefill
			prefill: {
				// +usage=Pods in the role. Default: 1
				// +ui:label=Replicas
				replicas: *1 | int & >=1
				// +usage=GPUs per prefill pod, for engine vllm. Default: gpus
				// +ui:label=GPUs
				gpus?: int & >=1 & <=16
			}
			// +usage=Decode pods (or groups, with nodes above 1)
			// +ui:label=Decode
			decode: {
				// +usage=Pods in the role. Default: 1
				// +ui:label=Replicas
				replicas: *1 | int & >=1
				// +usage=GPUs per decode pod, for engine vllm. Default: gpus
				// +ui:label=GPUs
				gpus?: int & >=1 & <=16
			}
		}
		// +usage=The model to serve, one of: a Hugging Face id, downloaded at start; a volume claim holding it; or an OCI image holding it, mounted as a volume (Kubernetes 1.35 or later). Required for vLLM; the simulator only takes its name
		// +ui:label=Model
		model?: {
			// +usage=A model on Hugging Face, downloaded when a pod starts into its cache
			// +ui:label=Hugging Face
			huggingFace?: {
				// +usage=Model id, such as Qwen/Qwen2.5-0.5B-Instruct
				// +ui:label=Model ID
				// +ui:placeholder=Qwen/Qwen2.5-0.5B-Instruct
				id: =~"^[A-Za-z0-9][-A-Za-z0-9_.]*/[A-Za-z0-9][-A-Za-z0-9_.]*$"
				// +usage=Branch, tag or commit of the model's repository. Default: main
				// +ui:label=Revision
				revision?: string
				// +usage=Hugging Face token, for a gated model, by Secret reference: the Secret is yours, in the Application's namespace
				// +ui:label=Token
				token?: {
					// +usage=Name of the Secret holding the token
					// +ui:label=Secret
					secret: string
					// +usage=Key of the token in the Secret. Default: HF_TOKEN
					// +ui:label=Key
					key: *"HF_TOKEN" | string
				}
			}
			// +usage=A PersistentVolumeClaim in the Application's namespace holding the model's files, mounted read-only
			// +ui:label=Volume
			volume?: {
				// +usage=Name of the claim
				// +ui:label=Claim
				claim: string
				// +usage=Directory in the claim holding the model. Default: its root
				// +ui:label=Path
				path: *"" | string
			}
			// +usage=An OCI image holding the model's files, mounted read-only as an image volume: needs Kubernetes 1.35 or later and containerd 2.1 or later
			// +ui:label=Image
			image?: {
				// +usage=Image reference, such as registry.example.com/models/qwen:2.5-0.5b
				// +ui:label=Reference
				reference: string
				// +usage=Directory in the image holding the model. Default: its root
				// +ui:label=Path
				path: *"" | string
				// +usage=When to pull the image
				// +ui:label=Pull Policy
				pullPolicy: *"IfNotPresent" | "Always" | "Never"
			}
		}
		// +usage=Name clients ask for in requests' model field. Default: the Hugging Face id, or the component's name
		// +ui:label=Served Name
		servedName?: string
		// +usage=vLLM's settings, for engines vllm and vllm-cpu
		// +ui:advanced
		// +ui:label=vLLM
		// +ui:showWhen=engine != "simulator"
		vllm?: {
			// +usage=Longest context, prompt and output, in tokens. Default: the model's
			// +ui:label=Max Model Length
			maxModelLen?: int & >=1
			// +usage=Share of each GPU's memory vLLM may use, from 0 to 1. Default: vLLM's, 0.9
			// +ui:label=GPU Memory Utilization
			gpuMemoryUtilization?: number & >0 & <=1
			// +usage=GPUs each pod splits the model over. Default: gpus
			// +ui:label=Tensor Parallel
			tensorParallel?: int & >=1
			// +usage=Weights and activations' type. Default: the model's
			// +ui:label=Data Type
			dtype?: "auto" | "half" | "float16" | "bfloat16" | "float32"
			// +usage=Memory for the KV cache on engine vllm-cpu, in GiB. Default: 2
			// +ui:label=CPU KV Cache (GiB)
			cpuKVCacheGiB: *2 | int & >=1
			// +usage=More vllm serve arguments, each one item, such as --enable-prefix-caching
			// +ui:label=Extra Arguments
			extraArgs?: [...string]
		}
		// +usage=Let vLLM run the Python the model's repository ships (vLLM's --trust-remote-code), which some models need. It runs in the pod with its access, so set trustRemoteCodeFor to the model too
		// +ui:advanced
		// +ui:label=Trust Remote Code
		trustRemoteCode: *false | bool
		// +usage=The model again, exactly as the model field gives it, to confirm trustRemoteCode is meant for it
		// +ui:advanced
		// +ui:label=Trust Remote Code For
		// +ui:showWhen=trustRemoteCode
		trustRemoteCodeFor?: string
		// +usage=API key vLLM requires of every request, by Secret reference: the Secret is yours, in the Application's namespace
		// +ui:advanced
		// +ui:label=API Key
		apiKey?: {
			// +usage=Name of the Secret holding the key
			// +ui:label=Secret
			secret: string
			// +usage=Key of the API key in the Secret. Default: VLLM_API_KEY
			// +ui:label=Key
			key: *"VLLM_API_KEY" | string
		}
		// +usage=The simulator's settings, for engine simulator
		// +ui:label=Simulator
		// +ui:showWhen=engine == "simulator"
		simulator?: {
			// +usage=random answers with generated text; echo answers with the request's own
			// +ui:label=Mode
			mode: *"random" | "echo"
			// +usage=Time before the first token, as a Go duration. Default: 100ms
			// +ui:label=Time to First Token
			// +ui:type=Duration
			timeToFirstToken: *"100ms" | =~"^[0-9]+(ms|s)$"
			// +usage=Time between later tokens, as a Go duration. Default: 20ms
			// +ui:label=Inter-Token Latency
			// +ui:type=Duration
			interTokenLatency: *"20ms" | =~"^[0-9]+(ms|s)$"
		}
		// +usage=Where vLLM keeps downloaded weights and compiled kernels: an emptyDir of size, gone with the pod, or a claim kept across restarts
		// +ui:advanced
		// +ui:label=Cache
		cache: {
			// +usage=Size of the emptyDir. Default: 20Gi
			// +ui:label=Size
			// +ui:type=Memory
			size: *"20Gi" | =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			// +usage=A PersistentVolumeClaim in the Application's namespace to use instead
			// +ui:label=Claim
			claim?: string
		}
		// +usage=Shared memory (/dev/shm) for vLLM's workers. Default: 2Gi
		// +ui:advanced
		// +ui:label=Shared Memory
		// +ui:type=Memory
		sharedMemory: *"2Gi" | =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		// +usage=Namespace of the Gateway, for a pool in gateway mode: its proxies send requests to the model servers directly
		// +ui:advanced
		// +ui:label=Gateway Namespace
		gatewayNamespace?: string
		// +usage=Image to run in place of the release's, such as a mirror's copy
		// +ui:advanced
		// +ui:label=Image
		image?: string
		// +usage=Secrets for pulling the images, in the Application's namespace
		// +ui:advanced
		// +ui:label=Image Pull Secrets
		imagePullSecrets?: [...string]
		// +usage=CPU and memory each pod requests (memory as its limit too). Default: 4 CPUs and 16Gi on vllm, 2 and 8Gi on vllm-cpu (Qwen2.5-0.5B with its 2 GiB KV cache peaks at about 7 GiB), 100m and 128Mi on the simulator
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Resources
		resources?: {
			// +usage=CPU, such as 4 or 500m
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, such as 16Gi
			// +ui:label=Memory
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=Node labels the pods must match, such as a GPU model's
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Node Selector
		nodeSelector?: [string]: string
		// +usage=Taints the pods tolerate, such as a GPU node pool's
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Tolerations
		tolerations?: [...{
			// +usage=Taint key. Default: every key, with operator Exists
			// +ui:label=Key
			key?: string
			// +usage=Equal matches the value; Exists any value
			// +ui:label=Operator
			operator: *"Equal" | "Exists"
			// +usage=Taint value, with operator Equal
			// +ui:label=Value
			value?: string
			// +usage=Effect to tolerate. Default: every effect
			// +ui:label=Effect
			effect?: "NoSchedule" | "PreferNoSchedule" | "NoExecute"
			// +usage=Seconds a NoExecute taint is tolerated before the pod is evicted
			// +ui:label=Toleration Seconds
			tolerationSeconds?: int
		}]
	}
}
