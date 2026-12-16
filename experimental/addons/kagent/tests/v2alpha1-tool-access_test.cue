import "vela/test"

_ta2: {
	definition: "../crates/kagent/v2alpha1/definitions/tool-access"
	context: {name: "sre", namespace: "team-a"}
}

_agentCR: {
	apiVersion: "api.kagent.dev/v1alpha3"
	kind:       "Agent"
	metadata: name: "sre"
	spec: {harnessRef: name: "runtime", template: inline: {modelConfig: name: "haiku", systemPrompt: "hi"}}
}

_tools2: mcpServers: [{
	name:      "kagent-tool-server"
	namespace: "kagent"
	tools: ["k8s_get_resources", "k8s_get_events", "k8s_patch_resource"]
	requireApproval: ["k8s_patch_resource"]
}]

"a server's tools split into a binding that runs and one that waits for approval": test.#TraitRender & _ta2 & {
	workload:  _agentCR
	parameter: _tools2
	expect: output: spec: template: inline: {
		modelConfig: name: "haiku"
		tools: [{
			mcp: {server: {kind: "RemoteMCPServer", name: "kagent-tool-server", namespace: "kagent", apiGroup?: _|_}, tools: ["k8s_get_resources", "k8s_get_events"], requireApproval?: _|_}
		}, {
			mcp: {server: {kind: "RemoteMCPServer", name: "kagent-tool-server"}, tools: ["k8s_patch_resource"], requireApproval: true}
		}]
	}
}

"a server with no approvals is one binding": test.#TraitRender & _ta2 & {
	workload: _agentCR
	parameter: mcpServers: [{name: "github", tools: ["get_issue"]}]
	expect: output: spec: template: inline: tools: [{mcp: {server: {name: "github", namespace?: _|_}, tools: ["get_issue"]}}]
}

"subagents from templates, after the servers": test.#TraitRender & _ta2 & {
	workload: _agentCR
	parameter: _tools2 & {agents: [{name: "researcher", description: "Reads the docs", template: "research"}]}
	expect: output: spec: template: inline: tools: [{mcp: _}, {mcp: _}, {subAgent: {name: "researcher", description: "Reads the docs", templateRef: name: "research"}}]
}

"on an AgentTemplate, the tools sit at the top of its spec": test.#TraitRender & _ta2 & {
	workload: {apiVersion: "api.kagent.dev/v1alpha3", kind: "AgentTemplate", metadata: name: "sre-base", spec: {modelConfig: name: "haiku", systemPrompt: "hi"}}
	parameter: mcpServers: [{name: "github", tools: ["get_issue"]}]
	expect: output: spec: {tools: [{mcp: tools: ["get_issue"]}], template?: _|_}
}

"refuses a grant of nothing": test.#TraitRender & _ta2 & {
	workload: _agentCR
	parameter: {}
	expect: error: =~"grant at least one MCP server or agent"
}

"refuses approval for a tool not granted": test.#TraitRender & _ta2 & {
	workload: _agentCR
	parameter: mcpServers: [{name: "github", tools: ["get_issue"], requireApproval: ["merge"]}]
	expect: error: =~"requireApproval names merge, which is not in the tools granted from github"
}

"refuses tools on an agent that runs a template": test.#TraitRender & _ta2 & {
	workload: {apiVersion: "api.kagent.dev/v1alpha3", kind: "Agent", metadata: name: "sre", spec: {harnessRef: name: "runtime", template: ref: name: "sre-base"}}
	parameter: _tools2
	expect: error: =~"this agent runs the template sre-base: grant tools on that kagent/v2alpha1/agent-template instead"
}

"refuses a second grant on one agent": test.#TraitRender & _ta2 & {
	workload: _agentCR & {spec: template: inline: tools: [{mcp: {server: {kind: "RemoteMCPServer", name: "x"}}}]}
	parameter: _tools2
	expect: error: =~"this agent has tools from another kagent/v2alpha1/tool-access trait already: put every grant in one"
}

_onAgent2: {
	definition: "../crates/kagent/v2alpha1/definitions/agent"
	context: {name: "sre", namespace: "team-a"}
	parameter: {harness: "runtime", template: inline: {model: name: "haiku", systemPrompt: "hi"}}
}

"the message counts the grants and the approvals": test.#ComponentStatus & _onAgent2 & {
	traits: [{definition: "../crates/kagent/v2alpha1/definitions/tool-access", parameter: _tools2}]
	expect: traits: "tool-access": {
		message: "Grants 3 tools from 1 server, 1 needs approval"
		details: servers: "kagent/kagent-tool-server: k8s_get_resources, k8s_get_events, k8s_patch_resource (approval: k8s_patch_resource)"
	}
}

"subagents alone": test.#ComponentStatus & _onAgent2 & {
	traits: [{definition: "../crates/kagent/v2alpha1/definitions/tool-access", parameter: agents: [{name: "researcher", description: "Reads the docs", template: "research"}]}]
	expect: traits: "tool-access": {message: "Grants 1 subagent", details: {subagents: "researcher (research)", servers?: _|_}}
}
