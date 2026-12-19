import "vela/test"

_pool: {
	definition: "../crates/llm-d/v1alpha1/definitions/inference-pool"
	context: {name: "qwen", appName: "chat", namespace: "ml"}
	mocks: "vela/helm": "#Render": $returns: resources: [
		{apiVersion: "inference.networking.k8s.io/v1", kind: "InferencePool", metadata: {name: "qwen", namespace: "ml"}, spec: selector: matchLabels: "llm-d.ai/pool": "qwen"},
		{apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "qwen-epp", namespace: "ml"}},
		{apiVersion: "v1", kind: "Service", metadata: {name: "qwen-epp", namespace: "ml"}},
	]
}

"smoke": test.#ComponentRender & _pool & {
	parameter: {}
	expect: output: kind: "InferencePool"
}
"smoke gw": test.#ComponentRender & _pool & {
	parameter: {mode: "gateway", scheduling: "prefill-decode", objectives: [{name: "chat", priority: 10}]}
	expect: output: kind: "InferencePool"
}
