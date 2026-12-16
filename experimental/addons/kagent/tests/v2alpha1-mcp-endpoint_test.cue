import "vela/test"

_ep2: {
	definition: "../crates/kagent/v2alpha1/definitions/mcp-endpoint"
	context: {name: "everything", namespace: "team-a"}
	workload: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: "everything"
		spec: template: spec: containers: [{name: "everything", image: "mcp/everything"}]
	}
	parameter: {description: "MCP's reference server", port: 3001}
}

"a RemoteMCPServer at the component's Service": test.#TraitRender & _ep2 & {
	expect: outputs: "mcp-server": {
		apiVersion: "api.kagent.dev/v1alpha3"
		kind:       "RemoteMCPServer"
		metadata: name: "everything"
		spec: {
			url:         "http://everything.team-a.svc.cluster.local:3001/mcp"
			description: "MCP's reference server"
			protocol:    "STREAMABLE_HTTP"
			timeout:     "30s"
		}
	}
}

"an SSE server on another path, shared with every namespace": test.#TraitRender & _ep2 & {
	parameter: {protocol: "SSE", path: "/sse", shareWith: from: "All"}
	expect: outputs: "mcp-server": spec: {url: "http://everything.team-a.svc.cluster.local:3001/sse", protocol: "SSE", allowedNamespaces: {from: "All", selector?: _|_}}
}

"refuses sharing with every namespace by label": test.#TraitRender & _ep2 & {
	parameter: shareWith: {from: "All", namespaceLabels: team: "a"}
	expect: error: =~"shareWith from All shares with every namespace: drop namespaceLabels"
}
