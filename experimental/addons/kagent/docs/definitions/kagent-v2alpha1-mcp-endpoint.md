Makes an MCP server a team runs as a component into a tool server kagent 1.x agents can use. kagent 1.x has no kmcp,
so the server is an ordinary workload, a `webservice` say, and the trait renders a RemoteMCPServer named for the
component, at its Service in the component's namespace: `http://<component>.<namespace>.svc.cluster.local:<port><path>`.

The component must expose the port as a Service named for it, as `webservice` does for a port with `expose: true`.
kagent lists the tools it finds in the RemoteMCPServer's status, and an agent is granted them by name with the
[`kagent/v2alpha1/tool-access`](/addons/catalog/kagent/definitions/kagent-v2alpha1-tool-access) trait. `shareWith` lets
agents in other namespaces use it too.

## Example

MCP's reference server, run from its image and offered to agents in `team-a`:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: everything
  namespace: team-a
spec:
  components:
    - name: everything
      type: webservice
      properties:
        image: mcp/everything
        cmd: ["npx", "@modelcontextprotocol/server-everything", "streamableHttp"]
        ports:
          - port: 3001
            expose: true
      traits:
        - type: kagent/v2alpha1/mcp-endpoint
          properties:
            description: MCP's reference server, with tools for trying out an agent
            port: 3001
```
