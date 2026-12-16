A Harness is the runtime agents run in: kagent's own, Claude Code or Codex. It names the worker pool the agents'
sandboxes run on, a WorkerPool in the same namespace, and the bucket path they are snapshotted to while idle, in the
object store Agent Substrate uses. The agent-substrate addon makes pools with its
[`agent-substrate/v1alpha1/worker-pool`](/addons/catalog/agent-substrate/definitions/agent-substrate-v1alpha1-worker-pool)
component; the kagent addon makes `kagent-default` in kagent's namespace.

A Harness has no status of its own, so it is healthy once it exists; an agent naming one that doesn't work says so in
its own health. `env` sets plain settings for the runtime and is stored as written, so a name that looks like a
credential (`*_TOKEN`, `*_KEY`, `PASSWORD`) is refused: a credential goes through the
[`kagent/v2alpha1/egress`](/addons/catalog/kagent/definitions/kagent-v2alpha1-egress) trait, injected at the gateway.
`memory` and `compaction` apply to the kagent runtime alone.
