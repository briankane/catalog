import "vela/test"

_a2: {
	definition: "../crates/kagent/v2alpha1/definitions/agent"
	context: {name: "sre", namespace: "team-a"}
}

_inline: {harness: "runtime", template: inline: {model: name: "haiku", description: "Looks into team-a's workloads", systemPrompt: "Look before you answer."}}

"an inline agent on a Harness": test.#ComponentRender & _a2 & {
	parameter: _inline
	expect: output: {
		apiVersion: "api.kagent.dev/v1alpha3"
		kind:       "Agent"
		metadata: name: "sre"
		spec: {
			harnessRef: name: "runtime"
			template: {
				inline: {
					modelConfig: {name: "haiku", namespace?: _|_}
					description:  "Looks into team-a's workloads"
					systemPrompt: "Look before you answer."
					tools?:       _|_
				}
				ref?: _|_
			}
			egressPolicyRefs?: _|_
		}
	}
}

"a model in another namespace, and the prompt from a ConfigMap": test.#ComponentRender & _a2 & {
	parameter: {harness: "kagent-default", template: inline: {model: {name: "default-model-config", namespace: "kagent"}, systemPromptFrom: {name: "prompts", key: "sre"}}}
	expect: output: spec: template: inline: {modelConfig: {name: "default-model-config", namespace: "kagent"}, systemPromptFrom: {name: "prompts", key: "sre"}, systemPrompt?: _|_}
}

"an agent running a template": test.#ComponentRender & _a2 & {
	parameter: {harness: "runtime", template: ref: "sre-base"}
	expect: output: spec: template: {ref: name: "sre-base", inline?: _|_}
}

"refuses a template that is neither inline nor a ref": test.#ComponentRender & _a2 & {
	parameter: {harness: "runtime", template: {}}
	expect: error: =~"template needs inline, the agent's own settings, or ref"
}

"refuses both inline and a ref": test.#ComponentRender & _a2 & {
	parameter: _inline & {template: ref: "sre-base"}
	expect: error: =~"template takes inline or ref: choose one"
}

"refuses an inline agent with no prompt": test.#ComponentRender & _a2 & {
	parameter: {harness: "runtime", template: inline: model: name: "haiku"}
	expect: error: =~"template.inline needs systemPrompt or systemPromptFrom"
}

"refuses two prompts": test.#ComponentRender & _a2 & {
	parameter: _inline & {template: inline: systemPromptFrom: {name: "p", key: "k"}}
	expect: error: =~"template.inline takes systemPrompt or systemPromptFrom: choose one"
}

"ready": test.#ComponentStatus & _a2 & {
	parameter: _inline
	observed: output: status: conditions: [for t in ["Accepted", "ResolvedRefs", "EgressPoliciesApplied", "Compatible", "Ready"] {type: t, status: "True"}]
	expect: {healthy: true, message: "Ready", details: {harness: "runtime", model: "haiku", a2aPath: "/api/a2a/team-a/sre"}}
}

"the first condition not met says why": test.#ComponentStatus & _a2 & {
	parameter: _inline
	observed: output: status: conditions: [
		{type: "Accepted", status: "True"},
		{type: "ResolvedRefs", status: "False", reason: "HarnessNotFound", message: "Harness runtime not found"},
		{type: "Ready", status: "False", reason: "Waiting"},
	]
	expect: {healthy: false, message: "ResolvedRefs: Harness runtime not found"}
}

"a condition with no message gives its reason": test.#ComponentStatus & _a2 & {
	parameter: _inline
	observed: output: status: conditions: [{type: "Accepted", status: "True"}, {type: "Ready", status: "False", reason: "SnapshotPending"}]
	expect: {healthy: false, message: "Ready: SnapshotPending"}
}

"waits for kagent before it has looked": test.#ComponentStatus & _a2 & {
	parameter: _inline
	expect: {healthy: false, message: "Waiting for kagent"}
}
