An agent on kagent 1.x: a model, a system prompt and the tools it may call, run by kagent in a sandbox on Agent
Substrate. It answers in kagent's UI and over [A2A](https://a2a-protocol.org), at the path in its status details.

Every agent names a Harness, the runtime it runs in, and through it the worker pool its sandbox lives on and where the
sandbox is snapshotted while the agent waits. kagent's namespace has `kagent-default` (and `claude-default` and
`codex-default` where the addon's `harnesses` turns them on); in any other namespace, make one with
[`kagent/v2alpha1/harness`](/addons/catalog/kagent/definitions/kagent-v2alpha1-harness), on a pool made with
[`agent-substrate/v1alpha1/worker-pool`](/addons/catalog/agent-substrate/definitions/agent-substrate-v1alpha1-worker-pool).

`template` holds what the agent is: its own settings in `inline`, or `ref`, the name of a
[`kagent/v2alpha1/agent-template`](/addons/catalog/kagent/definitions/kagent-v2alpha1-agent-template) several agents
share. An agent's tools come from the
[`kagent/v2alpha1/tool-access`](/addons/catalog/kagent/definitions/kagent-v2alpha1-tool-access) trait, and what it may
reach outside the cluster from the [`kagent/v2alpha1/egress`](/addons/catalog/kagent/definitions/kagent-v2alpha1-egress)
trait: a sandbox reaches nothing else.

The agent is healthy once kagent reports it Ready for its latest spec. Until then its message is the first condition
not met, in the order kagent works through them (Accepted, ResolvedRefs, EgressPoliciesApplied, Compatible, Ready),
with kagent's reason: a Harness or model that doesn't exist reads as `ResolvedRefs: ...`.

## Examples

A team's SRE agent, in its own namespace. The Harness runs on `workers`, a WorkerPool the team made with the
agent-substrate addon's `worker-pool` component. The model's key and the GitHub token are Secrets in `team-a`:

```shell
kubectl -n team-a create secret generic anthropic --from-literal=ANTHROPIC_API_KEY="$ANTHROPIC_API_KEY"
kubectl -n team-a create secret generic github --from-literal=token="$GITHUB_TOKEN"
```

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: sre-assistant
  namespace: team-a
spec:
  components:
    - name: runtime
      type: kagent/v2alpha1/harness
      properties:
        runtime: kagent
        workerPool: workers
        snapshotLocation: s3://ate-snapshots/team-a/
    - name: haiku
      type: kagent/v2alpha1/model
      properties:
        provider: Anthropic
        model: claude-haiku-4-5
        apiKeySecret:
          name: anthropic
          key: ANTHROPIC_API_KEY
    - name: sre
      type: kagent/v2alpha1/agent
      dependsOn: [runtime, haiku]
      properties:
        harness: runtime
        template:
          inline:
            model:
              name: haiku
            description: Looks into team-a's workloads and proposes fixes
            systemPrompt: |
              You help team-a's on-call engineer. Look before you answer, and ask before you change anything.
      traits:
        - type: kagent/v2alpha1/tool-access
          properties:
            mcpServers:
              - name: kagent-tool-server
                namespace: kagent
                tools: [k8s_get_resources, k8s_get_events, k8s_get_pod_logs, k8s_patch_resource]
                requireApproval: [k8s_patch_resource]
        - type: kagent/v2alpha1/egress
          properties:
            destinations:
              - origin: https://api.github.com
                credential:
                  header: Authorization
                  prefix: "Bearer "
                  secret:
                    name: github
                    key: token
```

The agent may call four of kagent's built-in tools, shared with `team-a` by the addon's `toolServer.shareWith`, and
waits for a person to approve each `k8s_patch_resource` in kagent's UI. Substrate snapshots it while it waits, freeing
the worker. It can reach `https://api.github.com`, and Substrate's egress gateway adds the token on the way out, so the
sandbox never holds it. The gateway reads the Secret only if the agent-substrate addon's `credentialAccess` lets this
atespace read `team-a`'s Secrets.

An agent in kagent's own namespace can use what the addon installed there: the `kagent-default` Harness, the default
model and the tool server, with no sharing needed.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: cluster-helper
  namespace: kagent
spec:
  components:
    - name: helper
      type: kagent/v2alpha1/agent
      properties:
        harness: kagent-default
        template:
          inline:
            model:
              name: default-model-config
            description: Answers questions about the cluster
            systemPrompt: |
              You answer questions about this cluster. Read what you need; never change anything.
      traits:
        - type: kagent/v2alpha1/tool-access
          properties:
            mcpServers:
              - name: kagent-tool-server
                tools: [k8s_get_resources, k8s_describe_resource, k8s_get_events]
```
