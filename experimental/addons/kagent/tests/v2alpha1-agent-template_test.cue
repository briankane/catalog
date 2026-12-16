import "vela/test"

_t2: {
	definition: "../crates/kagent/v2alpha1/definitions/agent-template"
	context: {name: "sre-base", namespace: "team-a"}
}

_base: {model: name: "haiku", systemPrompt: "Look before you answer."}

"an AgentTemplate with the inline settings at the top of its spec": test.#ComponentRender & _t2 & {
	parameter: _base
	expect: output: {
		apiVersion: "api.kagent.dev/v1alpha3"
		kind:       "AgentTemplate"
		metadata: name: "sre-base"
		spec: {modelConfig: name: "haiku", systemPrompt: "Look before you answer.", inline?: _|_}
	}
}

"refuses a template with no prompt": test.#ComponentRender & _t2 & {
	parameter: model: name: "haiku"
	expect: error: =~"needs systemPrompt or systemPromptFrom"
}

"refuses two prompts": test.#ComponentRender & _t2 & {
	parameter: _base & {systemPromptFrom: {name: "p", key: "k"}}
	expect: error: =~"takes systemPrompt or systemPromptFrom: choose one"
}

"healthy once applied, counting its tool bindings": test.#ComponentStatus & _t2 & {
	parameter: _base
	traits: [{definition: "../crates/kagent/v2alpha1/definitions/tool-access", parameter: mcpServers: [{name: "github", tools: ["get_issue"]}]}]
	expect: {healthy: true, message: "Template for haiku with 1 tool binding", details: model: "haiku"}
}
