## Finding a server's tools

kagent lists the tools of each server it can reach in the server's status:

```shell
kubectl -n team-a get remotemcpserver github -o jsonpath='{.status.discoveredTools[*].name}'
kubectl -n kagent get remotemcpserver kagent-tool-server -o jsonpath='{.status.discoveredTools[*].name}'
```

Name each tool the agent needs in `tools`: a server is never granted whole, and a tool left out isn't offered to the
agent at all. Tools in `requireApproval` pause the agent until a person approves the call in kagent's UI, and Agent
Substrate snapshots the agent while it waits. kagent takes one approval setting per server binding, so the trait
writes a server whose tools differ as two bindings, one that runs and one that waits.

A server in another namespace must share itself with the agent's namespace (`shareWith` on
[`kagent/v2alpha1/remote-mcp-server`](/addons/catalog/kagent/definitions/kagent-v2alpha1-remote-mcp-server) and
[`kagent/v2alpha1/mcp-endpoint`](/addons/catalog/kagent/definitions/kagent-v2alpha1-mcp-endpoint), or the addon's
`toolServer.shareWith` for kagent's built-in `kagent-tool-server`). If it doesn't, kagent refuses the agent, and the
agent's health says so.

## Subagents

`agents` lets the agent hand work to a
[`kagent/v2alpha1/agent-template`](/addons/catalog/kagent/definitions/kagent-v2alpha1-agent-template) in its namespace,
run inside its own sandbox through its own Harness. `description` is what the agent reads to decide when to.

The trait applies to an AgentTemplate too, granting the tools every agent running it gets. An agent that runs a
template takes its tools from it, so the trait on such an agent is refused, naming the template. One trait holds every
grant: an agent with tools from another `kagent/v2alpha1/tool-access` trait is refused.
