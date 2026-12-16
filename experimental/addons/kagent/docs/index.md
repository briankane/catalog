---
title: kagent
---

The kagent addon installs [kagent](https://kagent.dev), which runs AI agents in the cluster as Kubernetes objects. An
agent names a model, a system prompt and the MCP tools it may call, and you talk to it in kagent's UI or over
[A2A](https://a2a-protocol.org). The addon installs kagent's controller, UI and built-in tool server, and gives teams
definitions to declare the rest beside their applications: models, agents, MCP servers, and the tools each agent is
granted. Each definition has its own reference page, linked from the [addon's overview](/addons/catalog/kagent/).

## Choosing a line

kagent 1.x is a rewrite rather than an upgrade: a new API group, and agents that run in sandboxes on
[Agent Substrate](/addons/catalog/agent-substrate/) instead of as Deployments. The addon installs either, picked with
`line`:

| | `line=0.10` (default) | `line=1.x` |
| --- | --- | --- |
| kagent | 0.10.7 | 1.0.2 |
| An agent runs as | a Deployment | a gVisor or microVM sandbox on Agent Substrate, snapshotted while idle |
| Definitions | `kagent/v1alpha1/*`, on `kagent.dev` | `kagent/v2alpha1/*`, on `api.kagent.dev` |
| Database | a bundled PostgreSQL, or your own | a CloudNativePG cluster, or your own, as [below](#database-on-1x) |
| What an agent reaches | anything | only the origins an [`egress`](/addons/catalog/kagent/definitions/kagent-v2alpha1-egress) trait grants |
| Needs | Kubernetes 1.29 or later | Kubernetes 1.35 or later and the agent-substrate addon |

Both need KubeVela 1.12 or later. Nothing carries over between the lines, so moving an installed kagent from one to
the other is a cutover: [Upgrading from kagent 0.10](/addons/catalog/kagent/upgrading) walks through it.

Each line's definitions are an API line of the `kagent` crate, so an Application names each one in full, as
`kagent/v1alpha1/agent` or `kagent/v2alpha1/agent`. A bare `agent` is refused, naming the full type to use; the
installed definition is `kagent-v1alpha1-agent`. Only the definitions of the line installed are there. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named.

The rest of this page, up to [kagent 1.x on Agent Substrate](#kagent-1x-on-agent-substrate), is the default line,
0.10.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

kagent's UI and built-in agents use a default model, and its API key comes from a Secret in kagent's namespace. Create
the Secret first, then enable the addon:

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
kubectl create namespace kagent
kubectl -n kagent create secret generic kagent-openai --from-literal=OPENAI_API_KEY="$OPENAI_API_KEY"
vela addon enable kagent
```

This installs two charts from `oci://ghcr.io/kagent-dev/kagent/helm`, both at `0.10.7`, into the `kagent` namespace on
the hub cluster: `kagent-crds`, then `kagent`. The default model is OpenAI's `gpt-4.1-mini`, reading `OPENAI_API_KEY`
from the Secret `kagent-openai`. For another provider, name it and its Secret:

```shell
kubectl -n kagent create secret generic anthropic --from-literal=ANTHROPIC_API_KEY="$ANTHROPIC_API_KEY"
vela addon enable kagent defaultModel.provider=Anthropic defaultModel.model=claude-sonnet-4-5 \
  defaultModel.secret.name=anthropic defaultModel.secret.key=ANTHROPIC_API_KEY
```

To try kagent without a paid key, run a model locally with [Ollama](https://ollama.com). Pick one that can call tools,
such as `llama3.2`:

```shell
ollama pull llama3.2
vela addon enable kagent defaultModel.provider=Ollama defaultModel.model=llama3.2 \
  defaultModel.ollamaHost=http://host.k3d.internal:11434
```

(`host.k3d.internal` is how a k3d cluster reaches the machine it runs on; use your Ollama server's address otherwise.)
Check it is running:

```shell
vela status addon-kagent -n vela-system
kubectl -n kagent get modelconfig default-model-config
```

Then open kagent's UI. It isn't exposed outside the cluster (see [Who can reach kagent](#who-can-reach-kagent)):

```shell
kubectl -n kagent port-forward svc/kagent-ui 8080:8080
```

and browse to `http://localhost:8080`.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/kagent/parameters) page.

A parameter left unset sends nothing to the chart, so the chart's own default applies, except where the addon
deliberately differs from upstream: no built-in agents unless named, and a read-only tool server. For a chart setting
with no parameter, the hidden `values` parameter passes [chart values](https://github.com/kagent-dev/kagent/blob/v0.10.7/helm/kagent/values.yaml)
as they are, and overrides what the parameters set. kagent installs two charts, so `values` is keyed by chart name:

```shell
vela addon enable kagent values.kagent.controller.loglevel=debug
```

Nothing checks them, so use it at your own risk. The chart values that take a credential as plain text are refused,
since they would sit in the addon's Application and the Helm release: `providers.<provider>.apiKey`,
`providers.azureOpenAI.config.azureAdToken`, `database.postgres.url`, `grafana-mcp.grafana.serviceAccountToken`,
`oauth2-proxy.config.clientSecret` and `cookieSecret`, and `kagent-tools.tools.prometheus.password` and
`grafana.apiKey`. Each has a Secret-backed way in, named in the refusal.

### Chart version

`version` is the version of both charts, which kagent releases together. The charts are in an OCI registry, which the
`vela` installer pulls by exact version, so with it `version` is exact. With `installWith=flux` or `argo` it can be a
range within one 0.x minor, such as `~0.10.7`, which takes the newest chart in it each time the addon's Application
reconciles, and so upgrades kagent without an addon upgrade. kagent is still at 0.x, where a new minor can change what
the addon sets, so a range that reaches the next minor (`>=0.10 <1`, `^0`) is refused: moving to a new minor is a new
`version`, set with `vela addon upgrade`.

### Installing with Flux or Argo CD

By default the charts install with KubeVela's built-in `helmchart` component. If your platform runs its charts through
Flux or Argo CD, the addon can hand kagent to them instead:

```shell
vela addon enable kagent installWith=flux
```

With Flux, the addon creates an OCI `HelmRepository` and a `HelmRelease` per chart in `vela-system`, the `kagent` one
waiting for `kagent-crds`; it needs Flux 2.3 or later. With Argo CD, it creates an `Application` per chart in the
`argocd` namespace, the `kagent` one retrying until the CRDs exist; it needs Argo CD 3.1 or later, which reads each
chart straight from the OCI registry. Choosing `flux` makes the addon depend on the fluxcd addon 4.0.0 or later, and
`argo` on the argocd addon 1.0.0 or later (both in the experimental registry for now), which `vela addon enable`
installs first if they are missing. An older one already enabled is refused: upgrade it first.

### Clusters

The addon installs kagent on the hub alone, since every cluster needs its own model Secret. Name clusters to install it
on each of them too, after creating the Secret on each:

```shell
vela addon enable kagent clusters='{local,edge-1}'
```

Already running kagent, from a `helm install`, your own Argo CD Application or a Flux HelmRelease? [Already running
kagent?](/addons/catalog/kagent/already-running) has what the addon does with it, what it refuses, and how to hand it
over.

## Your first agent

A team brings its own model key, in its own namespace, and declares a model, an MCP server and an agent in one
Application:

```shell
kubectl create namespace team-a
kubectl -n team-a create secret generic openai --from-literal=OPENAI_API_KEY="$OPENAI_API_KEY"
```

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: triage-assistant
  namespace: team-a
spec:
  components:
    - name: gpt
      type: kagent/v1alpha1/model
      properties:
        provider: OpenAI
        model: gpt-4.1-mini
        apiKeySecret:
          name: openai
          key: OPENAI_API_KEY
    - name: everything
      type: kagent/v1alpha1/mcp-server
      properties:
        image: node:22-alpine
        command: npx
        args: ["-y", "@modelcontextprotocol/server-everything"]
    - name: triage
      type: kagent/v1alpha1/agent
      properties:
        model: gpt
        description: Answers questions about team-a's workloads
        systemPrompt: |
          You help team-a's on-call engineer. Look before you answer, and keep it short.
      traits:
        - type: kagent/v1alpha1/tool-access
          properties:
            mcpServers:
              - name: everything
                kind: MCPServer
                tools: [echo, get-sum]
        - type: kagent/v1alpha1/agent-runtime
          properties:
            resources:
              limits:
                memory: 512Mi
```

`vela status triage-assistant -n team-a` shows each component's health: the model `Accepted: OpenAI gpt-4.1-mini`, the
MCP server `Ready` once kmcp has it running, and the agent `Ready` once its Deployment is. The agent's details give its
A2A path, `/api/a2a/team-a/triage`.

Talk to it in kagent's UI, where it's listed with kagent's own agents, or over A2A through the controller, at
`http://localhost:8083/api/a2a/team-a/triage/` once it's forwarded:

```shell
kubectl -n kagent port-forward svc/kagent-controller 8083:8083
```

The model sits in the agent's namespace because kagent 0.10 reads an agent's model, and the model's Secret, from the
agent's own namespace. kagent's `default-model-config` is in kagent's namespace, so it serves the UI and the built-in
agents alone.

## Tools, and what an agent can do

An agent pod gets no Kubernetes permissions of its own: kagent makes a ServiceAccount for each agent and binds nothing
to it. What an agent can do is what the tool servers it's granted can do, so the addon keeps both of those explicit.

**The built-in tool server is read-only.** kagent's tool server, `kagent-tools`, gives agents Kubernetes, Helm, Istio,
Argo, Cilium and Prometheus tools. Upstream runs it with every verb on every resource, and with a `shell` tool that runs
any command in its pod. The addon runs it with a read-only ClusterRole that can't read Secrets, and without the shell
and write tools. Turn Secrets on with `toolServer.readSecrets=true`. The upstream server is `toolServer.access=admin`,
asked for by name, and `toolServer.access=off` runs none. `toolServer.groups` narrows what it offers, such as
`toolServer.groups='{k8s,helm}'`.

**Teams get the tool server only when it's shared.** kagent's own `kagent-tool-server` is for agents in kagent's
namespace alone. `toolServer.shareWith` adds a second one, `kagent-shared-tool-server`, for namespaces carrying a label,
or for every namespace with `from: All`. The label key has a dot and a slash in it, so on the command line escape the
dot:

```shell
vela addon enable kagent 'toolServer.shareWith.namespaceLabels.kagent-tools=shared'
kubectl label namespace team-a kagent-tools=shared
```

**Every tool is named.** The [`kagent/v1alpha1/tool-access`](/addons/catalog/kagent/definitions/kagent-v1alpha1-tool-access) trait grants
an agent its tools, server by server, with each tool it may call named: there is no way to grant a whole server.
`requireApproval` lists the tools a person must approve in kagent's UI before each call. A team using the shared
server writes, in its agent's traits:

```yaml
- type: kagent/v1alpha1/tool-access
  properties:
    mcpServers:
      - name: kagent-shared-tool-server
        namespace: kagent
        tools: [k8s_get_resources, k8s_get_events, k8s_get_pod_logs]
        requireApproval: [k8s_get_pod_logs]
```

**Read access is still a way out.** An agent that can read pod logs and fetch a URL can be talked into sending one to
the other, by text it reads in a log, an issue or a web page. Grant the fewest tools an agent needs, keep tools that
reach outside the cluster away from agents that read sensitive data, and put a NetworkPolicy on the agent's namespace
that allows the model provider and the tool servers and nothing else.

**Who may grant what is a platform decision.** The tool grant is a trait, and an agent's identity is the
[`kagent/v1alpha1/agent-runtime`](/addons/catalog/kagent/definitions/kagent-v1alpha1-agent-runtime) trait, so each can be restricted on
its own. With KubeVela's [definition restrictions](/docs/next/platform-engineers/auth/definition-restrictions),
a platform can let teams create `kagent/v1alpha1/agent` and `kagent/v1alpha1/model` while keeping `kagent/v1alpha1/tool-access` with the shared
server, `kagent/v1alpha1/agent-runtime` and `kagent/v1alpha1/mcp-server` (which runs any image) to itself.

### Who can reach kagent

kagent 0.10 trusts whoever calls it: its controller takes the user from a request header, and every agent's A2A
endpoint is on the controller's port. The addon keeps kagent's Services inside the cluster and offers no ingress, so
reach the UI and A2A with `kubectl port-forward` as above. Fronting kagent with oauth2-proxy is a chart setting the
addon doesn't make yet; it stays in `values` (`values.kagent.oauth2-proxy`, with its secrets in a Secret named in
`oauth2-proxy.config.existingSecret`).

## Built-in agents

kagent ships ten agents (`k8s`, `kgateway`, `istio`, `promql`, `observability`, `argo-rollouts`, `helm`,
`cilium-policy`, `cilium-manager`, `cilium-debug`), each an Agent in kagent's namespace on the default model. Upstream
runs them all; the addon runs those named:

```shell
vela addon enable kagent 'builtinAgents={k8s}'
```

Each one's tool list names write tools too, such as `k8s_patch_resource`, which the read-only tool server doesn't
offer, so a built-in agent on it can look but not change. `observability` brings the Grafana MCP server with it, and
needs a Grafana and a Prometheus to be any use; so do the Istio, Cilium, Argo Rollouts and kgateway agents need their
tools in the cluster. The addon doesn't install any of those.

## Models and credentials

Each team's agents use a [`kagent/v1alpha1/model`](/addons/catalog/kagent/definitions/kagent-v1alpha1-model) in their own namespace,
reading the key from a Secret the team creates there. No parameter or property takes a key itself. The model's page
lists the Secret each provider reads.

Models that need no key: Ollama, and on a cloud, Bedrock and Vertex AI with the agent pod's own cloud identity. Give the
agent that identity with the `kagent/v1alpha1/agent-runtime` trait, as an existing ServiceAccount or annotations for the one
kagent makes:

```yaml
- type: kagent/v1alpha1/agent-runtime
  properties:
    serviceAccount:
      annotations:
        eks.amazonaws.com/role-arn: arn:aws:iam::123456789012:role/triage-bedrock
```

## MCP servers

Two components give agents tools of their own:

- [`kagent/v1alpha1/mcp-server`](/addons/catalog/kagent/definitions/kagent-v1alpha1-mcp-server) runs an MCP server in the cluster from an
  image, with kmcp. A server that speaks MCP over its standard input and output, as most `npx` servers do, is bridged
  to HTTP for agents to reach.
- [`kagent/v1alpha1/remote-mcp-server`](/addons/catalog/kagent/definitions/kagent-v1alpha1-remote-mcp-server) names one running anywhere,
  by URL, with any headers it needs read from Secrets or ConfigMaps.

Once kagent has listed a server's tools, its status shows them:

```shell
kubectl -n team-a get remotemcpserver github -o jsonpath='{.status.discoveredTools[*].name}'
```

An MCP server is a workload like any other, and `kagent/v1alpha1/mcp-server` runs whatever image it's given: an `npx` server
pulls its code from npm each time it starts. Treat it as you would a Deployment.

## Database

kagent keeps sessions in PostgreSQL. By default the chart runs one in kagent's namespace, on a `500Mi` volume. It is for
trying kagent: its password is fixed, `kagent`, and it has no TLS. In production, give kagent a database of your own,
with its connection URL in a Secret in kagent's namespace:

```shell
kubectl -n kagent create secret generic kagent-db \
  --from-literal=url='postgres://kagent:<password>@db.example.com:5432/kagent?sslmode=require'
vela addon enable kagent database.external.secretName=kagent-db
```

The controller reads the URL from the Secret, mounted as a file, so it never passes through the addon. Agent memory,
`memory=true`, stores vectors and needs the [pgvector](https://github.com/pgvector/pgvector) extension in that database;
the bundled one has none, so memory needs `database.external`.

## Limitations

- **Prometheus and Grafana are yours to install.** The `observability` agent needs them, and the addon doesn't install
  them for it.
- **One grant and one runtime per agent.** KubeVela lets a component carry two traits of one type, and kagent's tool
  list is one list, so `kagent/v1alpha1/tool-access` refuses an agent that already has tools from another, and
  `kagent/v1alpha1/agent-runtime` the same. Put every grant in one trait.
- **A trait can't see the agent.** A trait's status sees only what the trait makes, so `kagent/v1alpha1/tool-access` reports what
  it granted, not whether kagent accepted it. A grant kagent refuses, such as a server not shared with the namespace,
  shows on the agent's own health.
- **Exact versions on the `vela` installer.** The charts are in an OCI registry, which `helmchart` pulls by exact
  version: a range needs `installWith=flux` or `argo`.
- **Each line keeps to its own versions.** A 1.x `version` on line 0.10 is refused, and the other way round: change
  `line` instead, as [Upgrading from kagent 0.10](/addons/catalog/kagent/upgrading) shows.
- **VelaUX cannot add these definitions to an application yet.** It lists them by their installed names, such as
  `kagent-v1alpha1-agent`, and writes that name as the type, which KubeVela refuses for a crate's definition. Write the
  Application in YAML, with the full `kagent/v1alpha1/agent` type, until VelaUX knows crates.

## kagent 1.x on Agent Substrate

With `line=1.x` the addon installs kagent 1.0.2, whose agents run in sandboxes on Agent Substrate: gVisor by default,
or microVMs on nodes with `/dev/kvm`. An agent's sandbox is snapshotted while it waits, for a person to approve a tool
call or for its next message, which frees the worker it ran on. It reaches nothing outside the cluster unless an
EgressPolicy grants the origin, and the credentials for those origins are added on the way out by Substrate's egress
gateway, so the agent never holds them.

### Before you install

- **Kubernetes 1.35 or later**, for the pod certificates Substrate issues (with feature gates set by hand below 1.37,
  which managed clusters can't do: see the agent-substrate addon's page).
- **The agent-substrate addon**, enabled and running. `vela addon enable kagent line=1.x` enables it first if it is
  missing, and the install waits for Substrate's API server before kagent starts.
- **The model's API key** in a Secret in `kagent`, as on 0.10.

### Install

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable agent-substrate
kubectl create namespace kagent
kubectl -n kagent create secret generic kagent-openai --from-literal=OPENAI_API_KEY="$OPENAI_API_KEY"
vela addon enable kagent line=1.x
```

With a local model on [Ollama](https://ollama.com) instead:

```shell
vela addon enable kagent line=1.x defaultModel.provider=Ollama defaultModel.model=llama3.2 \
  defaultModel.ollamaHost=http://host.k3d.internal:11434
```

The addon then:

- labels the `kagent` namespace `ate.dev/api-access=true`, so Substrate's network policy lets kagent call its API, and
  takes it over if it exists already;
- checks the agent-substrate addon is running and its API server ready, and fails naming what is missing if not;
- installs `kagent-crds`, then `kagent`, both at `1.0.2`, from `oci://ghcr.io/kagent-dev/kagent/helm`;
- has the chart make a WorkerPool, `kagent-default`, of gVisor workers, the `kagent-default` Harness on it, the default
  model, and the read-only tool server, `kagent-tool-server`.

kagent 1.x installs into `kagent` alone: it is the namespace the agent-substrate addon's default clients let call
Substrate's API, so another `namespace` is refused. Agents in other namespaces are fine; see
[Agents in other namespaces](#agents-in-other-namespaces).

### Parameters on 1.x

The shared parameters work as on 0.10: `version` (now within 1.x, such as `1.0.2`), `clusters`, `replicas`,
`highAvailability`, `monitoring`, `defaultModel` (which adds `Mistral`), `toolServer`, `watchNamespaces`, `tracing` (an
`http` or `https` URL on 1.x), `keepCRDs`, the Pods section, `imageRegistry` and `imagePullSecrets`. These are 1.x's
own:

| Parameter | Default | What it sets |
| --- | --- | --- |
| `workers.class` | `gvisor` | The sandbox class of `kagent-default`: `gvisor`, or `microvm` on nodes with `/dev/kvm` and a microVM SandboxConfig |
| `workers.replicas` | `1` | Worker pods, each hosting many sandboxes |
| `workers.image` | `ghcr.io/kagent-dev/substrate/ateworker-<class>:v1.0.1` | The worker image, matching the Substrate the agent-substrate addon installs |
| `workers.resources`, `.nodeSelector`, `.tolerations` | none | The worker pods' size and placement |
| `harnesses` | `[kagent]` | The default Harnesses to make: `kagent`, `claude` (Claude Code), `codex` |
| `snapshotLocation` | `s3://ate-snapshots/kagent/` | Where the default Harnesses snapshot to, the bundled RustFS's bucket by default |
| `runtimeDefaults.cpu`, `.memory` | `1`, `1Gi` | Each agent sandbox's size, unless its Harness says otherwise |
| `database.provider` | `cloudnative-pg` | Where the PostgreSQL comes from: `cloudnative-pg`, or `external`, as [below](#database-on-1x) |
| `database.instances`, `.storageSize`, `.storageClass` | `1`, `10Gi`, the default | The CloudNativePG cluster's size |
| `database.external.*` | see [below](#database-on-1x) | An external PostgreSQL's Secrets, roles and schema |
| `memory` | `false` | Agent memory, stored as vectors: needs pgvector in the database |
| `ui` | `true` | kagent's UI |

`builtinAgents` and the 0.10 `database` are 0.10's alone. The hidden `values` parameter passes
[chart values](https://github.com/kagent-dev/kagent/blob/v1.0.2/helm/kagent/values.yaml) as on 0.10, with the same
credentials refused, and one more: an auth mode other than `insecure` (`values.kagent.config.server.auth.mode`), which
needs an identity provider the addon doesn't set up yet.

### Database on 1.x

kagent 1.x keeps sessions, tasks and memory in PostgreSQL, with two logins: an owner, which creates the schema and
runs migrations, and a read/write login for everything else, each taking a role of the same name without `_user`.

By default the addon makes it with the [CloudNativePG](/addons/catalog/cloudnative-pg/) addon, which line 1.x
enables too: a cluster named `kagent-postgres` in `kagent`, one instance on a 10Gi volume. The cluster runs the same
setup as kagent's own
[setup.sql](https://github.com/kagent-dev/kagent/blob/v1.0.2/go/core/pkg/postgressetup/setup.sql) once, as it is
made, and the operator keeps the two logins. Their passwords are made in the cluster by a Job, in
`kagent-postgres-owner` and `kagent-postgres-readwrite`, each with the whole connection string under `uri`, which the
controller reads. No password or connection string passes through the addon. The connection is encrypted
(`sslmode=require`) but kagent doesn't check the database's certificate. With `memory=true`, the cluster makes the
pgvector extension as it starts; CloudNativePG's standard images carry it.

#### Your own database

Set `database.provider=external` to bring your own. Create the roles, logins and schema with kagent's setup.sql, as a
database administrator:

```shell
psql "$ADMIN_URL" --no-psqlrc --set=ON_ERROR_STOP=1 --single-transaction \
  --set=kagent_schema=kagent \
  --set=kagent_owner_role=kagent_owner --set=kagent_owner_user=kagent_owner_user \
  --set=kagent_owner_password="$OWNER_PASSWORD" \
  --set=kagent_readwrite_role=kagent_readwrite --set=kagent_readwrite_user=kagent_readwrite_user \
  --set=kagent_readwrite_password="$READWRITE_PASSWORD" \
  --file=setup.sql
```

Then put each login's connection string in its Secret in `kagent`, under the key the chart reads:

```shell
kubectl -n kagent create secret generic kagent-postgres-owner \
  --from-literal=ownerConnectionString='postgres://kagent_owner_user:<password>@db.example.com:5432/kagent?sslmode=require'
kubectl -n kagent create secret generic kagent-postgres-readwrite \
  --from-literal=readWriteConnectionString='postgres://kagent_readwrite_user:<password>@db.example.com:5432/kagent?sslmode=require'
```

The addon passes kagent the Secrets' names only, so the strings never pass through it. Other names, roles or a schema
other than `kagent` go in `database.external`:

```shell
vela addon enable kagent line=1.x database.provider=external database.external.ownerSecret=pg-owner database.external.readWriteSecret=pg-rw
```

With `database.external.clientCertificate=true` the logins use Substrate's pod certificates instead of passwords: the
connection strings then name the files under `/run/postgres.podcert.ate.dev`, and the agent-substrate addon must grant
kagent's controller those database users. `memory=true` needs the [pgvector](https://github.com/pgvector/pgvector)
extension in the database. The cloudnative-pg addon is enabled with line 1.x even for an external database.

### Your first agent on 1.x

An agent in `kagent` can use what the addon installed there: the `kagent-default` Harness, the default model
(`default-model-config`) and the tool server. The
[`kagent/v2alpha1/agent`](/addons/catalog/kagent/definitions/kagent-v2alpha1-agent) page has one, and a team's agent in
its own namespace, with tools waiting for approval and a GitHub token added at the gateway.

### Agents in other namespaces

An agent in a team's namespace needs, in that namespace:

- a WorkerPool, made with the agent-substrate addon's
  [`worker-pool`](/addons/catalog/agent-substrate/definitions/agent-substrate-v1alpha1-worker-pool) component, since a
  Harness runs on a pool in its own namespace;
- a [`kagent/v2alpha1/harness`](/addons/catalog/kagent/definitions/kagent-v2alpha1-harness) on that pool;
- a [`kagent/v2alpha1/model`](/addons/catalog/kagent/definitions/kagent-v2alpha1-model), or a model shared with it;
- the tool server shared with it, with `toolServer.shareWith`, if it uses kagent's built-in tools:

```shell
vela addon enable kagent line=1.x toolServer.shareWith.namespaceLabels.kagent-tools=shared
kubectl label namespace team-a kagent-tools=shared
```

A credential an [`egress`](/addons/catalog/kagent/definitions/kagent-v2alpha1-egress) trait names is read from a
Secret in the agent's namespace, and only where the agent-substrate addon's `credentialAccess` lets the atespace
kagent makes for that namespace read it.

MCP servers a team runs are plain components on 1.x, with the
[`kagent/v2alpha1/mcp-endpoint`](/addons/catalog/kagent/definitions/kagent-v2alpha1-mcp-endpoint) trait, and servers
running elsewhere are [`kagent/v2alpha1/mcp-remote`](/addons/catalog/kagent/definitions/kagent-v2alpha1-mcp-remote)
components. kmcp is gone, and so is 0.10's `mcp-server`.

### Limitations on 1.x

- **The `kagent` namespace only.** Substrate's default clients name kagent's controller there.
- **No sign-in.** kagent's API runs with auth mode `insecure`, so keep it inside the cluster, as on 0.10.
- **The database stays.** Disabling the addon leaves the `kagent-postgres` cluster and its Secrets; enabling it again
  takes them back.
- **microVM workers are untested** by the addon; gVisor is the default and what it is tested on.
- **The namespace stays.** Disabling the addon leaves `kagent`, with the Secrets you made in it.
- **VelaUX cannot add these definitions to an application yet**, as on 0.10. Write the Application in YAML, with the
  full `kagent/v2alpha1/agent` type.

## Uninstall

```shell
vela addon disable kagent
```

kagent's CRDs stay, and with them every Agent, ModelConfig and MCP server teams declared, unless `keepCRDs` was
`false`; with Flux and Argo CD too, the CRDs chart's release leaves them behind. kagent's controller is gone, so those
agents stop running. To remove the CRDs afterwards, delete the Applications that use them first, then:

```shell
kubectl get crd -o name | grep -E 'kagent\.dev$' | xargs kubectl delete
```
