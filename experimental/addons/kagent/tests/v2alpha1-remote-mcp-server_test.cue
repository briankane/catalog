import "vela/test"

_r2: {
	definition: "../crates/kagent/v2alpha1/definitions/remote-mcp-server"
	context: {name: "github", namespace: "team-a"}
}

_gh: {url: "https://api.githubcopilot.com/mcp/", description: "GitHub issues and pull requests"}

"a RemoteMCPServer on api.kagent.dev": test.#ComponentRender & _r2 & {
	parameter: _gh
	expect: output: {
		apiVersion: "api.kagent.dev/v1alpha3"
		kind:       "RemoteMCPServer"
		metadata: name: "github"
		spec: {url: "https://api.githubcopilot.com/mcp/", description: "GitHub issues and pull requests", protocol: "STREAMABLE_HTTP", timeout: "30s", tokenPassthrough?: _|_}
	}
}

"headers from a Secret, by reference": test.#ComponentRender & _r2 & {
	parameter: _gh & {headers: [{name: "Authorization", fromSecret: {name: "github", key: "header"}}]}
	expect: output: spec: headersFrom: [{name: "Authorization", valueFrom: {type: "Secret", name: "github", key: "header"}, value?: _|_}]
}

"the caller's token passed through": test.#ComponentRender & _r2 & {
	parameter: _gh & {tokenPassthrough: true}
	expect: output: spec: tokenPassthrough: true
}

"refuses an Authorization header with the caller's token": test.#ComponentRender & _r2 & {
	parameter: _gh & {tokenPassthrough: true, headers: [{name: "authorization", fromSecret: {name: "github", key: "header"}}]}
	expect: error: =~"tokenPassthrough sends the caller's token as Authorization: drop the Authorization header"
}

"refuses TLS settings on an http url": test.#ComponentRender & _r2 & {
	parameter: {url: "http://mcp.team-a:8080/mcp", description: "x", tls: disableVerify: true}
	expect: error: =~"tls applies to an https url"
}

"accepted, counting the tools kagent found": test.#ComponentStatus & _r2 & {
	parameter: _gh
	observed: output: status: {conditions: [{type: "Accepted", status: "True"}], discoveredTools: [{name: "get_issue"}, {name: "list_issues"}]}
	expect: {healthy: true, message: "Accepted: 2 tools", details: {url: "https://api.githubcopilot.com/mcp/", tools: "get_issue, list_issues"}}
}

"not accepted gives kagent's message": test.#ComponentStatus & _r2 & {
	parameter: _gh
	observed: output: status: conditions: [{type: "Accepted", status: "False", reason: "ReconcileFailed", message: "connection refused"}]
	expect: {healthy: false, message: "connection refused"}
}
