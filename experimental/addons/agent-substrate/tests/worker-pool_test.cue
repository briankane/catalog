import "vela/test"

_pool: {
	definition: "../crates/agent-substrate/v1alpha1/definitions/worker-pool"
	context: {name: "agents", namespace: "kagent"}
}

"a gVisor pool of one, on the worker image this line ships with": test.#ComponentRender & _pool & {
	expect: output: {
		apiVersion: "ate.dev/v1"
		kind:       "WorkerPool"
		metadata: {name: "agents", namespace: "kagent"}
		spec: {
			replicas: 1
			sandboxClasses: [{name: "gvisor", configRef?: _|_}]
			workerImage: "ghcr.io/kagent-dev/substrate/ateworker-gvisor:v1.0.1"
			template?:   _|_
		}
	}
}

"a microVM pool takes the microVM worker image, and a named sandbox config": test.#ComponentRender & _pool & {
	parameter: {class: "microvm", sandboxConfig: "firecracker", replicas: 3}
	expect: output: spec: {
		replicas: 3
		sandboxClasses: [{name: "microvm", configRef: name: "firecracker"}]
		workerImage: "ghcr.io/kagent-dev/substrate/ateworker-microvm:v1.0.1"
	}
}

"placement, resources and the pod's own labels reach the template": test.#ComponentRender & _pool & {
	parameter: {
		workerImage: "registry.example.com/substrate/ateworker-gvisor:v1.0.1"
		resources: {requests: {cpu: "2", memory: "4Gi"}, limits: memory: "8Gi"}
		nodeSelector: pool: "sandboxes"
		tolerations: [{key: "ate.dev/sandboxClass", operator: "Exists", effect: "NoSchedule"}]
		priorityClassName: "agents"
		serviceAccount:    "workers"
		podLabels: team:   "platform"
		podAnnotations: "example.com/owner": "platform"
	}
	expect: output: spec: {
		workerImage: "registry.example.com/substrate/ateworker-gvisor:v1.0.1"
		template: {
			resources: {requests: {cpu: "2", memory: "4Gi"}, limits: memory: "8Gi"}
			nodeSelector: pool: "sandboxes"
			tolerations: [{key: "ate.dev/sandboxClass", operator: "Exists", effect: "NoSchedule"}]
			priorityClassName:  "agents"
			serviceAccountName: "workers"
			labels: team:       "platform"
			annotations: "example.com/owner": "platform"
		}
	}
}

"refuses Agent Substrate's own label keys": test.#ComponentRender & _pool & {
	parameter: podLabels: "ate.dev/pool": "x"
	expect: error: =~"podLabels.ate.dev/pool: ate.dev keys belong to Agent Substrate, which sets them on its workers"
}

"refuses Agent Substrate's own annotation keys, subdomains too": test.#ComponentRender & _pool & {
	parameter: podAnnotations: "sandboxconfig.ate.dev/is-class-default": "true"
	expect: error: =~"podAnnotations.sandboxconfig.ate.dev/is-class-default: ate.dev keys belong to Agent Substrate"
}

"refuses a negative replica count": test.#ComponentRender & _pool & {
	parameter: replicas: -1
	expect: error: =~"replicas"
}

"healthy once the class resolves and every worker is ready": test.#ComponentStatus & _pool & {
	parameter: replicas: 2
	observed: output: status: {
		readyReplicas: 2
		replicas:      2
		sandboxClasses: [{name: "gvisor", configRef: name: "gvisor-default", conditions: [{type: "Resolved", status: "True", reason: "Resolved"}]}]
	}
	expect: {healthy: true, message: "2/2 gvisor workers ready", details: {class: "gvisor", ready: "2/2", sandboxConfig: "gvisor-default"}}
}

"not healthy while workers start, counting them": test.#ComponentStatus & _pool & {
	parameter: replicas: 2
	observed: output: status: {
		readyReplicas: 1
		sandboxClasses: [{name: "gvisor", configRef: name: "gvisor-default", conditions: [{type: "Resolved", status: "True", reason: "Resolved"}]}]
	}
	expect: {healthy: false, message: "1/2 gvisor workers ready"}
}

"not healthy when the sandbox config doesn't resolve, saying why": test.#ComponentStatus & _pool & {
	parameter: {class: "microvm", sandboxConfig: "firecracker"}
	observed: output: status: sandboxClasses: [{
		name: "microvm"
		conditions: [{type: "Resolved", status: "False", reason: "SandboxConfigNotFound", message: "SandboxConfig firecracker not found"}]
	}]
	expect: {healthy: false, message: "sandbox class microvm is not resolved: SandboxConfigNotFound: SandboxConfig firecracker not found"}
}

"waits for the controller before it reports anything": test.#ComponentStatus & _pool & {
	expect: {healthy: false, message: "Waiting for Agent Substrate's controller"}
}
