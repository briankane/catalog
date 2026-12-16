import "list"

"tool-access": {
	type:        "trait"
	description: "Grants a kagent 1.x agent its tools: each MCP server it may call with every tool named, the ones a person must approve first, and agent templates it may hand work to as subagents. One trait holds every grant."
	attributes: {
		appliesToWorkloads: ["agents.api.kagent.dev", "agenttemplates.api.kagent.dev"]
		// A trait's status sees only its own outputs, not the Agent it patches, so the agent's health is on its component.
		status: {
			customStatus: #"""
				_servers: *parameter.mcpServers | []
				_agents: *parameter.agents | []
				_count: len([for s in _servers for t in s.tools {t}])
				_approval: len([for s in _servers for t in *s.requireApproval | [] {t}])
				_parts: [
					if len(_servers) > 0 {"\(_count) tool\([if _count != 1 {"s"}, ""][0]) from \(len(_servers)) server\([if len(_servers) != 1 {"s"}, ""][0])"},
					if len(_agents) > 0 {"\(len(_agents)) subagent\([if len(_agents) != 1 {"s"}, ""][0])"},
				]
				_needs: [if _approval > 0 {", \(_approval) need\([if _approval == 1 {"s"}, ""][0]) approval"}, ""][0]
				message: "Grants \([if len(_parts) == 2 {"\(_parts[0]) and \(_parts[1])"}, if len(_parts) == 1 {_parts[0]}, "nothing"][0])\(_needs)"
				"""#
			details: #"""
				import "strings"
				if parameter.mcpServers != _|_ if len(parameter.mcpServers) > 0 {
					servers: strings.Join([for s in parameter.mcpServers {
						"\([if s.namespace != _|_ {"\(s.namespace)/"}, ""][0])\(s.name): \(strings.Join(s.tools, ", "))\([if s.requireApproval != _|_ if len(s.requireApproval) > 0 {" (approval: \(strings.Join(s.requireApproval, ", ")))"}, ""][0])"
					}], "; ")
				}
				if parameter.agents != _|_ if len(parameter.agents) > 0 {
					subagents: strings.Join([for a in parameter.agents {"\(a.name) (\(a.template))"}], ", ")
				}
				"""#
		}
	}
}

template: {
	_servers: *parameter.mcpServers | []
	_agents: *parameter.agents | []
	_total: len(_servers) + len(_agents)
	// An Agent holds its settings under template.inline; an AgentTemplate at the top of its spec.
	_isAgent: context.output.kind == "Agent"
	_current: [if _isAgent {*context.output.spec.template.inline.tools | _|_}, *context.output.spec.tools | _|_][0]

	errs: [
		if _total == 0 {"grant at least one MCP server or agent"},
		for s in _servers if s.requireApproval != _|_ for a in s.requireApproval if !list.Contains(s.tools, a) {
			"requireApproval names \(a), which is not in the tools granted from \(s.name)"
		},
		if _isAgent if context.output.spec.template.ref != _|_ {
			"this agent runs the template \(context.output.spec.template.ref.name): grant tools on that kagent/v2alpha1/agent-template instead"
		},
		if _current != _|_ {
			"this agent has tools from another kagent/v2alpha1/tool-access trait already: put every grant in one"
		},
	]

	// kagent takes one approval setting per binding, so a server whose tools differ becomes two bindings.
	_bindings: [
		for s in _servers {
			let approve = *s.requireApproval | []
			let free = [for t in s.tools if !list.Contains(approve, t) {t}]
			let server = {
				kind: "RemoteMCPServer"
				name: s.name
				if s.namespace != _|_ {namespace: s.namespace}
			}
			[
				if len(free) > 0 {mcp: {"server": server, tools: free}},
				if len(approve) > 0 {mcp: {"server": server, tools: approve, requireApproval: true}},
			]
		},
	]
	_tools: [
		for b in _bindings for t in b {t},
		for a in _agents {
			subAgent: {
				name:        a.name
				description: a.description
				templateRef: name: a.template
			}
		},
	]

	if _isAgent {
		patch: spec: template: inline: tools: _tools
	}
	if !_isAgent {
		patch: spec: tools: _tools
	}

	parameter: {
		// +usage=MCP servers the agent may call, each with every tool it may use named: a server's tools are listed in its status.discoveredTools
		// +ui:label=MCP Servers
		// +ui:rowKey=name
		// +ui:itemLabel=name
		mcpServers?: [...{
			// +usage=Name of the server: a kagent/v2alpha1/remote-mcp-server component, or kagent-tool-server in kagent's namespace for kagent's built-in tools
			// +ui:label=Name
			name: string
			// +usage=Namespace of the server, if not this one. The server must share itself with this namespace
			// +ui:label=Namespace
			namespace?: string
			// +usage=Tools the agent may call. An agent is never granted a whole server
			// +ui:label=Tools
			tools: [string, ...string] & list.MaxItems(50)
			// +usage=Tools a person must approve in kagent's UI before each call. Each must be in tools
			// +ui:label=Require Approval
			requireApproval?: [...string] & list.MaxItems(50)
		}]
		// +usage=Subagents the agent may hand work to, each a kagent/v2alpha1/agent-template in this namespace run inside the agent's own sandbox
		// +ui:label=Agents
		// +ui:rowKey=name
		// +ui:itemLabel=name
		agents?: [...{
			// +usage=Name the agent calls the subagent by
			// +ui:label=Name
			name: string
			// +usage=When to hand work to it: the agent reads this to decide
			// +ui:label=Description
			description: string
			// +usage=The kagent/v2alpha1/agent-template it runs
			// +ui:label=Template
			template: string
		}]
	}
}
