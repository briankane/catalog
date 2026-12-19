import "vela/test"

_ms: {
	definition: "../crates/llm-d/v1alpha1/definitions/model-server"
	context: {name: "qwen-sim", namespace: "ml"}
}

"smoke sim": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", engine: "simulator"}
	expect: output: kind: "Deployment"
}
"smoke vllm": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", model: huggingFace: id: "Qwen/Qwen2.5-0.5B-Instruct"}
	expect: output: kind: "Deployment"
}
"smoke pd": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", model: huggingFace: id: "Qwen/Qwen2.5-0.5B-Instruct", disaggregation: {prefill: {}, decode: {}}}
	expect: output: kind: "DisaggregatedSet"
}
"smoke multi": test.#ComponentRender & _ms & {
	parameter: {pool: "qwen", nodes: 2, gpus: 4, model: huggingFace: id: "Qwen/Qwen2.5-0.5B-Instruct"}
	expect: output: kind: "LeaderWorkerSet"
}
