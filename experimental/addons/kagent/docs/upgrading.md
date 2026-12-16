---
title: Upgrading from kagent 0.10
---

kagent 1.x isn't an upgrade of 0.10 in place. It has a new API group (`api.kagent.dev` for `kagent.dev`), its agents
run in sandboxes on Agent Substrate rather than as Deployments, and its database has a different schema. Nothing
carries over: not the agents, not their sessions or memory, not the models or MCP servers. So the addon moves between
the two by changing `line`, not `version`, and only on a fresh enable: an `upgrade` that changes the line is refused,
pointing here.

Plan it as a cutover. kagent 0.10 keeps running until you disable it, and the two can't run in one cluster through
the addon at the same time.

## 1. Keep a copy

Save what teams declared, for reference while you rewrite it, and anything in 0.10's database you want to keep:

```shell
kubectl get agents.kagent.dev,modelconfigs.kagent.dev,remotemcpservers.kagent.dev,mcpservers.kagent.dev -A -o yaml > kagent-0.10.yaml
vela ls -A | grep -E 'kagent/v1alpha1|kagent-v1alpha1'
```

The bundled PostgreSQL's volume goes when the addon is disabled; with `database.external`, the database stays, but
kagent 1.x doesn't read it.

## 2. Get Agent Substrate ready

kagent 1.x needs Kubernetes 1.35 or later and the agent-substrate addon. Enable it, and check it is running, before
touching kagent:

```shell
vela addon enable agent-substrate
vela status addon-agent-substrate -n vela-system
```

kagent 1.x gets a CloudNativePG cluster of its own by default. To keep using your own server, prepare it and its two
Secrets as [Database on 1.x](/addons/catalog/kagent/#database-on-1x) shows, and add `database.provider=external`
below: it can be the server 0.10 used, with a new schema and new logins.

## 3. Disable kagent 0.10

```shell
vela addon disable kagent
```

With `keepCRDs` (the default), 0.10's CRDs stay, and with them the Agents and models teams declared, which no
controller runs any more. Their Applications still reference `kagent/v1alpha1/*`, whose definitions go with the
addon, so they stop reconciling: rewrite them in step 5, or delete them.

## 4. Enable kagent 1.x

```shell
vela addon enable kagent line=1.x
```

with the same `defaultModel`, `toolServer` and Pods settings as before; `builtinAgents` has no counterpart on 1.x.

## 5. Rewrite the Applications

Each team's Application moves to the `kagent/v2alpha1` definitions:

| 0.10 (`kagent/v1alpha1/...`) | 1.x (`kagent/v2alpha1/...`) |
| --- | --- |
| `model` | `model`, almost as it was: `apiKeyPassthrough` and `shareWith` keep their meaning |
| `agent` | `agent`: `harness` names a Harness, and the model and prompt move under `template.inline` |
| `tool-access` | `tool-access`: `agents` now hands work to an `agent-template`, run inside the agent's sandbox |
| `remote-mcp-server` | `mcp-remote`, as it was apart from the name, which fits VelaUX |
| `mcp-server` | a `webservice` (or any workload) with the `mcp-endpoint` trait |
| `agent-runtime` | gone: an agent's sandbox is sized by the addon's `runtimeDefaults`, and placed by its WorkerPool |
| none | `harness`, `agent-template`, `sandbox-template`, and the `egress` trait |

An agent outside `kagent` also needs a WorkerPool and a Harness in its namespace, and anything it reaches outside the
cluster granted by an `egress` trait: [Agents in other namespaces](/addons/catalog/kagent/#agents-in-other-namespaces)
lists what. The [`kagent/v2alpha1/agent`](/addons/catalog/kagent/definitions/kagent-v2alpha1-agent) page has a whole
team's agent to start from.

## 6. Tidy up

Once nothing references them, remove 0.10's CRDs, which hold the old objects:

```shell
kubectl get crd -o name | grep -E '\.kagent\.dev$' | grep -v 'api\.kagent\.dev$' | xargs kubectl delete
```

## Going back

The way back is the same cutover the other way: disable the addon, then `vela addon enable kagent` with `line` unset.
kagent 0.10 starts with an empty database unless `database.external` points at the one it used before.
