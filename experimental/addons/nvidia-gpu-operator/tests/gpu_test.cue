import "vela/test"

_base: {
	definition: "nvidia-gpu/v1alpha1/gpu"
	context: {name: "vector-search", namespace: "search"}
}

_deploy: _base & {
	workload: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: "vector-search"
		spec: template: spec: containers: [{name: "vector-search", image: "search:1.0"}, {name: "proxy", image: "envoy:1.33"}]
	}
}

// The toleration GPU node pools are usually tainted with.
_tol: {key: "nvidia.com/gpu", operator: "Exists", effect: "NoSchedule"}

"one GPU for the component's container, tolerating GPU nodes": test.#TraitRender & _deploy & {
	parameter: {}
	expect: output: spec: template: spec: {
		containers: [
			{name: "vector-search", resources: {limits: {"nvidia.com/gpu": 1} @exact()}},
			{name: "proxy", resources?: _|_},
		] @exact()
		tolerations: [_tol] @exact()
		affinity?:         _|_
		runtimeClassName?: _|_
	}
}

"a named container, with two GPUs": test.#TraitRender & _deploy & {
	parameter: {count: 2, container: "proxy"}
	expect: output: spec: template: spec: containers: [
		{name: "vector-search", resources?: _|_},
		{name: "proxy", resources: limits: "nvidia.com/gpu": 2},
	] @exact()
}

"a MIG profile as its own resource, under the mixed strategy": test.#TraitRender & _deploy & {
	parameter: resource: "nvidia.com/mig-1g.10gb"
	expect: output: spec: template: spec: containers: [{name: "vector-search", resources: limits: {"nvidia.com/mig-1g.10gb": 1} @exact()}, _] @exact()
}

"products and minMemory become node affinity on the labels GPU feature discovery writes": test.#TraitRender & _deploy & {
	parameter: {products: ["NVIDIA-A100-SXM4-80GB", "NVIDIA-H100-80GB-HBM3"], minMemory: 40960}
	expect: output: spec: template: spec: affinity: {
		nodeAffinity: {
			requiredDuringSchedulingIgnoredDuringExecution: {
				nodeSelectorTerms: [{
					matchExpressions: [
						{key: "nvidia.com/gpu.product", operator: "In", values: ["NVIDIA-A100-SXM4-80GB", "NVIDIA-H100-80GB-HBM3"]},
						{key: "nvidia.com/gpu.memory", operator: "Gt", values: ["40959"]},
					] @exact()
				}] @exact()
			} @exact()
		} @exact()
	} @exact()
}

"tolerate false leaves the tolerations alone": test.#TraitRender & _deploy & {
	parameter: tolerate: false
	expect: output: spec: template: spec: tolerations?: _|_
}

"runtimeClassName for nodes whose containerd doesn't run NVIDIA's runtime by default": test.#TraitRender & _deploy & {
	parameter: runtimeClassName: "nvidia"
	expect: output: spec: template: spec: runtimeClassName: "nvidia"
}

"a StatefulSet's pods": test.#TraitRender & _base & {
	workload: {apiVersion: "apps/v1", kind: "StatefulSet", metadata: name: "vector-search", spec: template: spec: containers: [{name: "vector-search", image: "search:1.0"}]}
	parameter: {}
	expect: output: spec: template: spec: containers: [{name: "vector-search", resources: limits: "nvidia.com/gpu": 1}]
}

"a Job's pods": test.#TraitRender & _base & {
	workload: {apiVersion: "batch/v1", kind: "Job", metadata: name: "vector-search", spec: template: spec: {restartPolicy: "Never", containers: [{name: "vector-search", image: "search:1.0"}]}}
	parameter: {}
	expect: output: spec: template: spec: {
		containers: [{name: "vector-search", resources: limits: "nvidia.com/gpu": 1}]
		tolerations: [_tol]
	}
}

"a CronJob's pods, through its job template": test.#TraitRender & _base & {
	workload: {apiVersion: "batch/v1", kind: "CronJob", metadata: name: "vector-search", spec: {schedule: "0 * * * *", jobTemplate: spec: template: spec: containers: [{name: "vector-search", image: "search:1.0"}]}}
	parameter: {}
	expect: output: spec: {
		jobTemplate: spec: template: spec: {
			containers: [{name: "vector-search", resources: limits: "nvidia.com/gpu": 1}]
			tolerations: [_tol]
		}
		template?: _|_
	}
}

"keeps the workload's own tolerations": test.#TraitRender & _base & {
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "vector-search", spec: template: spec: {
		containers: [{name: "vector-search", image: "search:1.0"}]
		tolerations: [{key: "spot", operator: "Exists"}]
	}}
	parameter: {}
	expect: output: spec: template: spec: tolerations: [{key: "spot", operator: "Exists"}, _tol] @exact()
}

"refuses a resource that isn't NVIDIA's": test.#TraitRender & _deploy & {
	parameter: resource: "amd.com/gpu"
	expect: error: =~"amd\\.com/gpu"
}

"refuses no GPUs": test.#TraitRender & _deploy & {
	parameter: count: 0
	expect: error: =~"count"
}

"says what each pod asks for, and where": test.#ComponentStatus & {
	definition: "fixtures/deployment"
	context: {name: "vector-search", namespace: "search"}
	parameter: image: "search:1.0"
	traits: [{definition: "nvidia-gpu/v1alpha1/gpu", parameter: {count: 2, products: ["NVIDIA-A100-SXM4-80GB", "NVIDIA-H100-80GB-HBM3"], minMemory: 40960}}]
	expect: traits: "nvidia-gpu-v1alpha1-gpu": {
		healthy: true
		message: "2 nvidia.com/gpu per pod, on NVIDIA-A100-SXM4-80GB or NVIDIA-H100-80GB-HBM3, with at least 40960 MiB of GPU memory. A pod no GPU node can take waits as Pending, saying so in its events"
		details: {count: "2", resource: "nvidia.com/gpu"}
	}
}

"says what each pod asks for, with the defaults": test.#ComponentStatus & {
	definition: "fixtures/deployment"
	context: {name: "vector-search", namespace: "search"}
	parameter: image: "search:1.0"
	traits: [{definition: "nvidia-gpu/v1alpha1/gpu", parameter: {}}]
	expect: traits: "nvidia-gpu-v1alpha1-gpu": {
		healthy: true
		message: "1 nvidia.com/gpu per pod, on any GPU node. A pod no GPU node can take waits as Pending, saying so in its events"
	}
}
