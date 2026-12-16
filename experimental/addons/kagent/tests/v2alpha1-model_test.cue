import "vela/test"

_m2: {
	definition: "../crates/kagent/v2alpha1/definitions/model"
	context: {name: "haiku", namespace: "team-a"}
}

_haiku: {provider: "Anthropic", model: "claude-haiku-4-5", apiKeySecret: {name: "anthropic", key: "ANTHROPIC_API_KEY"}}

"an Anthropic model with its key from a Secret, on api.kagent.dev": test.#ComponentRender & _m2 & {
	parameter: _haiku
	expect: output: {
		apiVersion: "api.kagent.dev/v1alpha3"
		kind:       "ModelConfig"
		metadata: name: "haiku"
		spec: {
			provider:           "Anthropic"
			model:              "claude-haiku-4-5"
			apiKeySecret:       "anthropic"
			apiKeySecretKey:    "ANTHROPIC_API_KEY"
			tokenPassthrough?:  _|_
			allowedNamespaces?: _|_
		}
	}
}

"a Mistral model, numbers written as the CR's strings": test.#ComponentRender & _m2 & {
	parameter: {provider: "Mistral", model: "mistral-small-latest", apiKeySecret: {name: "mistral", key: "MISTRAL_API_KEY"}, mistral: {temperature: 0.2, topP: 0.9, maxTokens: 1024, timeout: 60}}
	expect: output: spec: {provider: "Mistral", mistral: {temperature: "0.2", topP: "0.9", maxTokens: 1024, timeout: 60}}
}

"an Ollama model needs no key": test.#ComponentRender & _m2 & {
	parameter: {provider: "Ollama", model: "llama3.2", ollama: host: "http://host.k3d.internal:11434"}
	expect: output: spec: {provider: "Ollama", apiKeySecret?: _|_, ollama: host: "http://host.k3d.internal:11434"}
}

"an Azure OpenAI model takes kagent's API version unless one is named": test.#ComponentRender & _m2 & {
	parameter: {provider: "AzureOpenAI", model: "gpt-4.1-mini", apiKeySecret: {name: "azure", key: "KEY"}, azureOpenAI: endpoint: "https://shop.openai.azure.com"}
	expect: output: spec: azureOpenAI: {azureEndpoint: "https://shop.openai.azure.com", apiVersion?: _|_}
}

"the caller's token as the key": test.#ComponentRender & _m2 & {
	parameter: {provider: "OpenAI", model: "gpt-4.1-mini", apiKeyPassthrough: true}
	expect: output: spec: {tokenPassthrough: true, apiKeyPassthrough?: _|_}
}

"shared with labelled namespaces": test.#ComponentRender & _m2 & {
	parameter: _haiku & {shareWith: namespaceLabels: team: "sre"}
	expect: output: spec: allowedNamespaces: {from: "Selector", selector: matchLabels: team: "sre"}
}

"refuses Mistral with no key": test.#ComponentRender & _m2 & {
	parameter: {provider: "Mistral", model: "mistral-small-latest"}
	expect: error: =~"provider Mistral needs apiKeySecret"
}

"refuses a provider block for another provider": test.#ComponentRender & _m2 & {
	parameter: _haiku & {mistral: maxTokens: 10}
	expect: error: =~"mistral applies to provider Mistral, and this model's provider is Anthropic"
}

"refuses sharing by selector with no labels": test.#ComponentRender & _m2 & {
	parameter: _haiku & {shareWith: from: "Selector"}
	expect: error: =~"shareWith from Selector needs namespaceLabels"
}

"accepted with its references resolved, naming the provider and model": test.#ComponentStatus & _m2 & {
	parameter: _haiku
	observed: output: status: conditions: [{type: "Accepted", status: "True"}, {type: "ResolvedRefs", status: "True"}]
	expect: {healthy: true, message: "Accepted: Anthropic claude-haiku-4-5", details: {provider: "Anthropic", model: "claude-haiku-4-5", secret: "anthropic/ANTHROPIC_API_KEY"}}
}

"a missing Secret names the condition and kagent's message": test.#ComponentStatus & _m2 & {
	parameter: _haiku
	observed: output: status: conditions: [{type: "Accepted", status: "True"}, {type: "ResolvedRefs", status: "False", reason: "SecretNotFound", message: "Secret team-a/anthropic not found"}]
	expect: {healthy: false, message: "ResolvedRefs: Secret team-a/anthropic not found"}
}

"not healthy until kagent has seen the latest spec": test.#ComponentStatus & _m2 & {
	parameter: _haiku
	observed: output: {metadata: generation: 2, status: {observedGeneration: 1, conditions: [{type: "Accepted", status: "True"}, {type: "ResolvedRefs", status: "True"}]}}
	expect: healthy: false
}

"waits for kagent before it has looked": test.#ComponentStatus & _m2 & {
	parameter: _haiku
	expect: {healthy: false, message: "Waiting for kagent"}
}
