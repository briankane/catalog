"agent-template": {
	type:        "component"
	description: "Settings several kagent 1.x agents share, or that an agent hands work to as a subagent: an AgentTemplate with a model, a system prompt and, through the kagent/v2alpha1/tool-access trait, its tools."
	attributes: {
		workload: {
			definition: {
				apiVersion: "api.kagent.dev/v1alpha3"
				kind:       "AgentTemplate"
			}
			type: "agenttemplates.api.kagent.dev"
		}
		// An AgentTemplate has no status: kagent reads it when an agent names it.
		status: {
			healthPolicy: "isHealth: true"
			customStatus: #"""
				_tools: len(*context.output.spec.tools | [])
				message: "Template for \(context.output.spec.modelConfig.name) with \(_tools) tool binding\([if _tools != 1 {"s"}, ""][0])"
				"""#
			details: #"""
				model: [
					if context.output.spec.modelConfig.namespace != _|_ {"\(context.output.spec.modelConfig.namespace)/\(context.output.spec.modelConfig.name)"},
					context.output.spec.modelConfig.name,
				][0]
				"""#
		}
	}
}

template: {
	errs: [
		if parameter.systemPrompt == _|_ && parameter.systemPromptFrom == _|_ {"needs systemPrompt or systemPromptFrom"},
		if parameter.systemPrompt != _|_ && parameter.systemPromptFrom != _|_ {"takes systemPrompt or systemPromptFrom: choose one"},
	]

	output: {
		apiVersion: "api.kagent.dev/v1alpha3"
		kind:       "AgentTemplate"
		metadata: name: context.name
		spec: {
			modelConfig: name: parameter.model.name
			if parameter.model.namespace != _|_ {modelConfig: namespace: parameter.model.namespace}
			for k in ["description", "systemPrompt", "systemPromptFrom", "outputSchema"] if parameter[k] != _|_ {(k): parameter[k]}
		}
	}

	parameter: {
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
}
