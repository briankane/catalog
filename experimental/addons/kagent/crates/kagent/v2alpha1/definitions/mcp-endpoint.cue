"mcp-endpoint": {
	type:        "trait"
	description: "Makes the MCP server a component runs into a tool server kagent 1.x agents can use: a RemoteMCPServer, named after the component, pointing at its Service."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps"]
		podDisruptive: false
		// The RemoteMCPServer's own status, with the tools kagent found, is read with kubectl or in kagent's UI.
		status: {
			customStatus: #"""
				message: "MCP server \(context.name) at \(parameter.protocol) \(context.name).\(context.namespace):\(parameter.port)\(parameter.path)"
				"""#
		}
	}
}

template: {
	errs: [
		if parameter.shareWith != _|_ if parameter.shareWith.from == "Selector" && parameter.shareWith.namespaceLabels == _|_ {
			"shareWith from Selector needs namespaceLabels, the labels a namespace must carry"
		},
		if parameter.shareWith != _|_ if parameter.shareWith.from == "All" && parameter.shareWith.namespaceLabels != _|_ {
			"shareWith from All shares with every namespace: drop namespaceLabels"
		},
	]

	outputs: "mcp-server": {
		apiVersion: "api.kagent.dev/v1alpha3"
		kind:       "RemoteMCPServer"
		metadata: name: context.name
		spec: {
			// The component's Service, as webservice names it: the component's name, in its namespace.
			url:         "http://\(context.name).\(context.namespace).svc.cluster.local:\(parameter.port)\(parameter.path)"
			description: parameter.description
			protocol:    parameter.protocol
			timeout:     parameter.timeout
			if parameter.shareWith != _|_ {
				allowedNamespaces: {
					from: parameter.shareWith.from
					if parameter.shareWith.namespaceLabels != _|_ {selector: matchLabels: parameter.shareWith.namespaceLabels}
				}
			}
		}
	}

	parameter: {
		// +usage=What the server offers. Agents read it when choosing a tool
		// +ui:label=Description
		description: string
		// +usage=Port of the component's Service the server listens on
		// +ui:label=Port
		port: int & >=1 & <=65535
		// +usage=Path of the MCP endpoint
		// +ui:label=Path
		path: *"/mcp" | string & =~"^/"
		// +usage=STREAMABLE_HTTP, or SSE for an older server
		// +ui:label=Protocol
		protocol: *"STREAMABLE_HTTP" | "SSE"
		// +usage=How long a call may take, such as 30s or 2m
		// +ui:advanced
		// +ui:label=Timeout
		timeout: *"30s" | string & =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
		// +usage=Let agents in other namespaces use this server. Default: this namespace alone
		// +ui:advanced
		// +ui:label=Share With
		shareWith?: {
			// +usage=Selector shares it with namespaces carrying namespaceLabels; All with every namespace
			// +ui:label=From
			from: *"Selector" | "All"
			// +usage=Labels a namespace must carry, with from Selector
			// +ui:label=Namespace Labels
			namespaceLabels?: [string]: string
		}
	}
}
