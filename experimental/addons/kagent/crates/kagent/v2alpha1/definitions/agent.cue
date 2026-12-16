agent: {
	type:        "component"
	description: "A kagent 1.x agent: a model, a system prompt and, through the kagent/v2alpha1/tool-access trait, the tools it may call. kagent runs it in a sandbox on Agent Substrate, through the Harness named, and it answers over A2A and in kagent's UI."
	attributes: {
		// Not agents.api.kagent.dev: the CLI applies an addon's definitions before its chart installs the Agent CRD,
		// and the definition webhook refuses a workload type it can't resolve.
		workload: {
			definition: {
				apiVersion: "api.kagent.dev/v1alpha3"
				kind:       "Agent"
			}
			type: "agents.api.kagent.dev"
		}
		status: {
			healthPolicy: #"""
				_conds: *context.output.status.conditions | []
				// Unhealthy while kagent has not yet seen the latest spec.
				_observed: [if context.output.status.observedGeneration != _|_ if context.output.metadata.generation != _|_ {context.output.status.observedGeneration >= context.output.metadata.generation}, true][0]
				isHealth: _observed && len([for c in _conds if c.type == "Ready" && c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_conds: *context.output.status.conditions | []
				// The first condition not met, in the order kagent works through them.
				_down: [for t in ["Accepted", "ResolvedRefs", "EgressPoliciesApplied", "Compatible", "Ready"] for c in _conds if c.type == t && c.status != "True" {c}]
				_ready: [for c in _conds if c.type == "Ready" && c.status == "True" {c}]
				message: [
					for c in _down if c.message != _|_ if c.message != "" {"\(c.type): \(c.message)"},
					for c in _down if c.reason != _|_ {"\(c.type): \(c.reason)"},
					if len(_ready) > 0 {"Ready"},
					"Waiting for kagent",
				][0]
				"""#
			details: #"""
				harness: context.output.spec.harnessRef.name
				if context.output.spec.template.ref != _|_ {template: context.output.spec.template.ref.name}
				if context.output.spec.template.inline != _|_ {
					model: [
						if context.output.spec.template.inline.modelConfig.namespace != _|_ {"\(context.output.spec.template.inline.modelConfig.namespace)/\(context.output.spec.template.inline.modelConfig.name)"},
						context.output.spec.template.inline.modelConfig.name,
					][0]
				}
				a2aPath: "/api/a2a/\(context.output.metadata.namespace)/\(context.output.metadata.name)"
				"""#
		}
	}
}

template: {
	_inline: parameter.template.inline
	_ref:    parameter.template.ref

	errs: [
		if _inline == _|_ && _ref == _|_ {"template needs inline, the agent's own settings, or ref, a kagent/v2alpha1/agent-template to run"},
		if _inline != _|_ && _ref != _|_ {"template takes inline or ref: choose one"},
		if _inline != _|_ if _inline.systemPrompt == _|_ && _inline.systemPromptFrom == _|_ {"template.inline needs systemPrompt or systemPromptFrom"},
		if _inline != _|_ if _inline.systemPrompt != _|_ && _inline.systemPromptFrom != _|_ {"template.inline takes systemPrompt or systemPromptFrom: choose one"},
	]

	output: {
		apiVersion: "api.kagent.dev/v1alpha3"
		kind:       "Agent"
		metadata: name: context.name
		spec: {
			harnessRef: name: parameter.harness
			if _ref != _|_ {template: ref: name: _ref}
			if _inline != _|_ {
				template: inline: {
					modelConfig: name: _inline.model.name
					if _inline.model.namespace != _|_ {modelConfig: namespace: _inline.model.namespace}
					for k in ["description", "systemPrompt", "systemPromptFrom", "outputSchema"] if _inline[k] != _|_ {(k): _inline[k]}
				}
			}
		}
	}

	parameter: {
		// +usage=The Harness the agent runs in: a kagent/v2alpha1/harness component in this namespace, or kagent-default (and claude-default, codex-default where enabled) in kagent's
		// +ui:label=Harness
		// +ui:placeholder=kagent-default
		harness: string
		// +usage=What the agent is: its own settings, or a kagent/v2alpha1/agent-template shared by several agents
		// +ui:label=Template
		template: {
			// +usage=The agent's own settings
			// +ui:label=Inline
			inline?: {
				// +usage=The model the agent thinks with: a kagent/v2alpha1/model component in this namespace, or one shared with it
				// +ui:label=Model
				model: {
					// +usage=Name of the model
					// +ui:label=Name
					name: string
					// +usage=Namespace of the model, if not this one. The model must share itself with this namespace
					// +ui:label=Namespace
					namespace?: string
				}
				// +usage=What the agent does, shown in kagent's UI and to agents that hand it work
				// +ui:label=Description
				description?: string
				// +usage=The agent's instructions. Give this or systemPromptFrom
				// +ui:label=System Prompt
				// +ui:type=TextArea
				systemPrompt?: string
				// +usage=The agent's instructions, read from a ConfigMap in this namespace
				// +ui:advanced
				// +ui:label=System Prompt From
				systemPromptFrom?: {
					// +usage=Name of the ConfigMap
					// +ui:label=Name
					name: string
					// +usage=Key in the ConfigMap holding the prompt
					// +ui:label=Key
					key: string
				}
				// +usage=JSON Schema the agent's final answer must match
				// +ui:advanced
				// +ui:label=Output Schema
				outputSchema?: {...}
			}
			// +usage=Name of a kagent/v2alpha1/agent-template in this namespace
			// +ui:label=Ref
			ref?: string
		}
	}
}
