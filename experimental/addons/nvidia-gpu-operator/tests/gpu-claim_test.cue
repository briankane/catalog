import "vela/test"

_base: {
	definition: "nvidia-gpu/v1alpha1/gpu-claim"
	context: {name: "llm-batch", namespace: "ml"}
}

_job: _base & {
	workload: {
		apiVersion: "batch/v1"
		kind:       "Job"
		metadata: name: "llm-batch"
		spec: template: spec: {restartPolicy: "Never", containers: [{name: "llm-batch", image: "batch:1.0"}, {name: "logs", image: "fluent-bit:4.0"}]}
	}
}

"each pod claims one GPU of class gpu.nvidia.com, through a template": test.#TraitRender & _job & {
	parameter: {}
	expect: {
		outputs: claim: {
			apiVersion: "resource.k8s.io/v1"
			kind:       "ResourceClaimTemplate"
			metadata: name: "llm-batch-gpu"
			spec: {
				spec: devices: requests: [{
					name: "gpu"
					exactly: {deviceClassName: "gpu.nvidia.com", count: 1} @exact()
				}] @exact()
			} @exact()
		}
		output: spec: template: spec: {
			resourceClaims: [{name: "gpu", resourceClaimTemplateName: "llm-batch-gpu"}] @exact()
			containers: [
				{name: "llm-batch", resources: claims: [{name: "gpu"}] @exact()},
				{name: "logs", resources?: _|_},
			] @exact()
		}
	}
}

"products and minMemory become CEL selectors on the DRA driver's attributes": test.#TraitRender & _job & {
	parameter: {count: 2, products: ["NVIDIA H100 80GB HBM3"], minMemory: 81920}
	expect: outputs: claim: spec: spec: devices: requests: [{
		exactly: {
			count: 2
			selectors: [
				{cel: expression: #"device.attributes["gpu.nvidia.com"].productName in ["NVIDIA H100 80GB HBM3"]"#},
				{cel: expression: #"device.capacity["gpu.nvidia.com"].memory.compareTo(quantity("81920Mi")) >= 0"#},
			] @exact()
		}
	}]
}

"share puts every pod on one claim": test.#TraitRender & _job & {
	parameter: {share: true, container: "logs"}
	expect: {
		outputs: claim: {
			kind: "ResourceClaim"
			metadata: name: "llm-batch-gpu"
			spec: devices: requests: [{name: "gpu", exactly: deviceClassName: "gpu.nvidia.com"}]
		}
		output: spec: template: spec: {
			resourceClaims: [{name: "gpu", resourceClaimName: "llm-batch-gpu"}] @exact()
			containers: [{name: "llm-batch", resources?: _|_}, {name: "logs", resources: claims: [{name: "gpu"}]}] @exact()
		}
	}
}

"a Deployment's pods": test.#TraitRender & _base & {
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "llm-batch", spec: template: spec: containers: [{name: "llm-batch", image: "batch:1.0"}]}
	parameter: {}
	expect: output: spec: template: spec: resourceClaims: [{name: "gpu", resourceClaimTemplateName: "llm-batch-gpu"}]
}

"a CronJob's pods, through its job template": test.#TraitRender & _base & {
	workload: {apiVersion: "batch/v1", kind: "CronJob", metadata: name: "llm-batch", spec: {schedule: "0 * * * *", jobTemplate: spec: template: spec: containers: [{name: "llm-batch", image: "batch:1.0"}]}}
	parameter: {}
	expect: output: spec: {
		jobTemplate: spec: template: spec: resourceClaims: [{name: "gpu", resourceClaimTemplateName: "llm-batch-gpu"}]
		template?: _|_
	}
}

"refuses no GPUs": test.#TraitRender & _job & {
	parameter: count: 0
	expect: error: =~"count"
}

"refuses a product name with a quote, which would break the selector": test.#TraitRender & _job & {
	parameter: products: [#"A100" || true"#]
	expect: error: =~"products"
}

"a template is ready as soon as it exists": test.#ComponentStatus & {
	definition: "fixtures/deployment"
	context: {name: "llm-batch", namespace: "ml"}
	parameter: image: "batch:1.0"
	traits: [{definition: "nvidia-gpu/v1alpha1/gpu-claim", parameter: {count: 2, products: ["NVIDIA H100 80GB HBM3"]}}]
	expect: traits: "nvidia-gpu-v1alpha1-gpu-claim": {
		healthy: true
		message: "Each pod claims 2 GPUs of class gpu.nvidia.com, NVIDIA H100 80GB HBM3. The scheduler allocates them as it places each pod"
		details: {deviceClass: "gpu.nvidia.com", count: "2", claim: "llm-batch-gpu"}
	}
}

"a shared claim is unhealthy until it is allocated": test.#ComponentStatus & {
	definition: "fixtures/deployment"
	context: {name: "llm-batch", namespace: "ml"}
	parameter: image: "batch:1.0"
	traits: [{definition: "nvidia-gpu/v1alpha1/gpu-claim", parameter: share: true}]
	expect: traits: "nvidia-gpu-v1alpha1-gpu-claim": {
		healthy: false
		message: "Every pod shares 1 GPU of class gpu.nvidia.com, not allocated yet: the scheduler allocates it with the first pod it places"
	}
}

"a shared claim, allocated": test.#ComponentStatus & {
	definition: "fixtures/deployment"
	context: {name: "llm-batch", namespace: "ml"}
	parameter: image: "batch:1.0"
	traits: [{definition: "nvidia-gpu/v1alpha1/gpu-claim", parameter: share: true}]
	observed: traits: "nvidia-gpu-v1alpha1-gpu-claim": outputs: claim: status: allocation: devices: results: [{request: "gpu", driver: "gpu.nvidia.com", pool: "node-a", device: "gpu-0"}]
	expect: traits: "nvidia-gpu-v1alpha1-gpu-claim": {
		healthy: true
		message: "Every pod shares 1 GPU of class gpu.nvidia.com, allocated on node-a: gpu-0"
	}
}
