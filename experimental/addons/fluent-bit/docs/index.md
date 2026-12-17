---
title: Fluent Bit
---

The Fluent Bit addon runs [Fluent Bit](https://fluentbit.io) on every node through the
[Fluent Operator](https://github.com/fluent/fluent-operator), so every pod's logs are collected in one place. A platform
team enables it with the outputs it runs for everyone; an app team then picks how much more it wants, from its own
Application:

| A team wants | It uses | Its logs go |
| --- | --- | --- |
| Its logs parsed, or some lines dropped, for every output | The [`logs` trait](#parsing-and-dropping-a-components-logs) on a component | To the platform's outputs, as the trait says |
| Sinks of its own, with credentials in its own namespace | A [`pipeline` component](#a-pipeline-of-your-own) | To the platform's outputs and its own sinks |
| Its namespace's volume capped, or noise dropped for every component | A [`pipeline` component](#dropping-and-throttling-a-namespace) with `drop` or `throttle` | To the platform's outputs and its own sinks, less what it drops |

The definitions are the `v1alpha1` API line of the `fluent-bit` crate, so an Application names each one in full, as
`fluent-bit/v1alpha1/pipeline`, which stays on that line when a later one ships beside it. A bare `pipeline` is
refused, naming the full type to use; the installed definition is `fluent-bit-v1alpha1-pipeline`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable fluent-bit 'outputs[0].name=loki' 'outputs[0].type=loki' 'outputs[0].host=loki.o11y-system.svc'
```

This installs the Fluent Operator chart `4.5.0` (operator `3.12.0`, Fluent Bit `5.2.1`) from
`https://fluent.github.io/helm-charts` into the `fluent` namespace, on every cluster, or the ones `clusters` names.
The operator runs Fluent Bit as a DaemonSet called `fluent-bit`, tolerating every taint, so every node's logs are read.
Fluentd, which the chart can also install, is left out, and so are its CRDs. Check it is running:

```shell
vela status addon-fluent-bit -n vela-system
kubectl -n fluent get pods
```

Each log carries its pod's namespace, name, container and labels, KubeVela's `app.oam.dev/name` and
`app.oam.dev/component` among them. A line that is JSON is parsed into the record's fields.

### Parameters

| Parameter | Default | What it does |
| --- | --- | --- |
| `outputs` | none | The [platform's outputs](#platform-outputs): every pod's logs go to each one |
| `credentialsSecret` | `fluent-bit-output-credentials` | The Secret in `fluent` the outputs' [credentials](#credentials) are read from |
| `teamPipelines` | `true` | Lets teams add [pipelines](#a-pipeline-of-your-own). Off, the agents read no team's pipeline and the definitions aren't installed |
| `podMetadata.labels` | `true` | Each log carries its pod's labels |
| `podMetadata.annotations` | `false` | Each log carries its pod's annotations |
| `podDirectives` | `true` | Lets a pod pick a parser, or keep its logs out, with the annotations the [`logs` trait](#parsing-and-dropping-a-components-logs) writes |
| `nodeLogs` | `false` | Collects the kubelet's and the container runtime's logs from each node's systemd journal too |
| `multiline` | `false` | Joins Go, Python and Java stack traces into one record each |
| `buffer.type` | `filesystem` | Where logs wait on their way to an output: [on the node's disk, or in memory](#buffering) |
| `buffer.outputLimit` | `1G` | How much each platform output may hold on a node's disk |
| `monitoring` | `false` | ServiceMonitors for the agents and the operator, for the prometheus addon |
| `version` | `4.5.0` | The Fluent Operator chart version, exact |
| `fluentBitImage` | the chart's | The Fluent Bit version the agents run |

`resources`, `nodeSelector`, `tolerations`, `affinity` and `priorityClassName` set the agents' pods, `operatorResources`
the operator's, and `imageRegistry` and `imagePullSecrets` pull both images from a mirror. Anything else the chart
takes goes in `values`, keyed by release, which wins over a parameter setting the same key. The chart installs twice:
`fluent-operator` is the operator alone, and `fluent-bit` the agents and their inputs and filters, so the agents' keys
go under `fluent-bit`:

```yaml
values:
  fluent-operator:
    operator: {logLevel: debug}
  fluent-bit:
    fluentbit: {hostNetwork: true}
```

The agents are installed after the operator and removed before it, so the operator is there to finish them.

### Chart version

`version` is an exact chart version, `4.5.0` or later in major 4. A Job applies the Fluent Bit CRDs before the chart,
from the operator release that chart version ships, which it reads from the chart repository's index: Helm never
upgrades a chart's CRDs. Where clusters can't reach GitHub, `crdsURL` points the Job at a mirror with the same layout.

### Installing with Flux or Argo CD

`installWith=flux` installs the two releases as Flux HelmReleases, and `installWith=argo` as Argo CD Applications,
either of which needs its addon enabled first. The CRDs come from the same Job either way.

### Beside the vector and alloy addons

Each cluster has one log tailer. Enabling the addon fails at its `fluent-bit-check` step while the vector addon's agent
tails pod logs, or the alloy addon has `logs.collect` on, saying which to change:

```shell
vela addon enable vector source=datadog-agent   # or disable the vector addon
vela addon enable alloy logs.collect=off        # keeps Alloy's events, traces, profiles and metrics
```

## Platform outputs

Each entry in `outputs` is one Fluent Bit output, which the addon writes in the `fluent` namespace, where teams can't
change it:

```yaml
outputs:
  - name: loki
    type: loki
    host: loki.o11y-system.svc
  - name: search
    type: opensearch
    host: opensearch.logging.svc
    index: platform
    tls: true
    credentials:
      keys: {httpUser: opensearch-user, httpPassword: opensearch-password}
  - name: alerts
    type: datadog
    namespaces: [payments, shop]
    credentials:
      keys: {apiKey: datadog-api-key}
```

| Type | Sends to | Default port |
| --- | --- | --- |
| `loki` | Loki's push API, labelled by namespace, app and component, or the `labels` given | 3100 |
| `opentelemetry` | An OTLP/HTTP endpoint, such as an OpenTelemetry Collector or ClickStack | 4318 |
| `elasticsearch`, `opensearch` | An index, `fluent-bit` by default | 9200 |
| `http` | JSON lines to any endpoint | 80 |
| `splunk` | Splunk's HTTP Event Collector | 8088 |
| `datadog` | Datadog's log intake, `http-intake.logs.datadoghq.com` unless `host` says otherwise | 443 |
| `forward` | Fluentd, Fluent Bit or Vector, over Fluent's forward protocol | 24224 |
| `s3` | Objects in a bucket, as the agents' own cloud identity, or on an `endpoint` such as SeaweedFS | |
| `stdout` | The agents' own log, for a first look | |

Each output takes every namespace's logs, a team's included, unless `namespaces` names some. With `nodeLogs`, the
outputs with no `namespaces` take the nodes' logs too.

### Credentials

Credentials are never parameters. `credentials.keys` names, for each credential an output type takes, the key that
holds it in one Secret, `fluent-bit-output-credentials` in the `fluent` namespace (or the one `credentialsSecret`
names):

| Credential | Types |
| --- | --- |
| `httpUser`, `httpPassword` | loki, opentelemetry, elasticsearch, opensearch, http, splunk |
| `bearerToken`, `tenantID` | loki |
| `cloudAuth` | elasticsearch |
| `apiKey` | datadog |
| `splunkToken` | splunk |
| `username`, `password` | forward |

Make the Secret before enabling, or after:

```shell
kubectl create namespace fluent
kubectl -n fluent create secret generic fluent-bit-output-credentials \
  --from-literal=opensearch-user=platform --from-literal=opensearch-password=... --from-literal=datadog-api-key=...
```

Or make it as a Config, which VelaUX shows under Configs, and distribute it to the `fluent` namespace of each
cluster the addon runs on. Name the Config `fluent-bit-output-credentials`, as the outputs read the Secret by that
name:

```shell
vela config create fluent-bit-output-credentials -t fluent-bit-output-credentials \
  'credentials.opensearch-user=platform' 'credentials.opensearch-password=...' 'credentials.datadog-api-key=...'
vela config distribute fluent-bit-output-credentials -t local/fluent
```

The agents and the outputs with no credentials start without the Secret. The outputs that name credentials wait for
it, at the addon's `fluent-bit-credentials` step, until it has every key they name: the Fluent Operator renders no
config at all while an output names a Secret or key that is missing. The step reads the Secret on the hub; on another
cluster, make sure it is there before the addon reaches it.

A credential can't go in `headers`: Fluent Bit reads a header only as text, or from the agents' environment, which
any team's Secret values could name. An OTLP collector that wants an API key as a header needs one of the
credentials above, or a network policy in its place.

## Parsing and dropping a component's logs

The `logs` trait sets how the agents read one component's logs, from each of its pods as it starts:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: payments
  namespace: payments
spec:
  components:
    - name: api
      type: webservice
      properties:
        image: ghcr.io/acme/payments-api:1.4.2
      traits:
        - type: fluent-bit/v1alpha1/logs
          properties:
            parser: json
            drop:
              levels: [debug]
              paths: [/healthz, /readyz]
```

| Property | What it does |
| --- | --- |
| `parser` | Parses each line as `json`, `logfmt`, `nginx`, `apache2` or `syslog-rfc5424`, merging its fields into the record |
| `drop.levels` | Drops lines whose `level` field is one of these, in any case |
| `drop.paths` | Drops lines with one of these paths: a parsed `path` starting with it, or a line containing it |
| `exclude` | Collects none of the component's logs |

Dropped lines are dropped before any output sees them, the platform's included. That's the point: it's where a team
cuts what its logs cost. A platform that needs every line of some namespace, for audit say, should not rely on
teams leaving them in.

The trait writes annotations on the pod template (`fluentbit.io/parser`, `fluentbit.io/exclude` and the addon's own
drop annotations), so the pods roll when it changes. `podDirectives=false` turns parsers and `exclude` off
cluster-wide; the drop annotations still apply.

## A pipeline of your own

A `pipeline` component sends its namespace's logs to sinks of the team's own, as well as to the platform's outputs,
with credentials from a Secret in the namespace:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: payments-logs
  namespace: payments
spec:
  components:
    - name: logs
      type: fluent-bit/v1alpha1/pipeline
      properties:
        sinks:
          - name: opensearch
            type: opensearch
            host: search.payments.internal
            index: payments
            tls: true
            credentials:
              secret: payments-opensearch
              keys: {httpUser: username, httpPassword: password}
```

A sink takes every pod's logs in the namespace, and none of any other namespace's, whatever it says: the agents
re-tag each namespace's logs and give a namespace's pipeline only its own. Sinks are per namespace, not per
component: the Fluent Operator doesn't yet route a namespaced output by a record's fields. Use the `logs` trait to
parse or drop one component's lines.

The sink types and their credentials are the platform's, less `s3`, which would write as the agents' own identity,
and less the Elasticsearch `cloudAuth`. While the Secret or a key it names is missing, that sink sends nothing; the
others carry on. The component is healthy once applied: the operator reports nothing back, so
`kubectl -n fluent logs deploy/fluent-operator` is where a skipped sink shows.

### Dropping and throttling a namespace

`drop` and `throttle` on a pipeline apply to every pod in the namespace, before every output, the platform's
included:

```yaml
    - name: logs
      type: fluent-bit/v1alpha1/pipeline
      properties:
        drop:
          levels: [debug, trace]
          paths: [/healthz]
        throttle:
          rate: 1000
```

`throttle.rate` caps the namespace at that many lines a second, averaged over `window` intervals of `interval`
(5 of `1s` by default), dropping the rest, so one noisy pod can't flood the outputs. A pipeline with no `sinks` does
only this.

## What keeps a team to its own logs

Fluent Bit runs one config on every node, built from the platform's objects and every team's. The addon installs a
ValidatingAdmissionPolicy, `fluent-bit-tenancy`, that holds every namespaced Fluent Bit object outside `fluent` to
the shapes the definitions write, whoever writes it: a user with kubectl, or KubeVela applying an Application's
`k8s-objects` component. It refuses:

| Refused | Because |
| --- | --- |
| `FluentBit`, `Collector`, `Parser` and `MultilineParser` objects | The operator runs a namespace's `FluentBit` as an agent, with the node's paths and the cluster-wide RBAC it names |
| `matchRegex` on an `Output` or `Filter` | The operator's namespace prefix doesn't group it, so an alternation reaches every namespace |
| Filters other than a `grep` exclude of the drop shapes and a `throttle` | Lua, `nest` and `modify` read the agent's own files or relabel records as another namespace's |
| Outputs other than the sink types above, and fields they don't need | A `file` output writes on the node; others sign as the agents' own identity |
| A `service` on a `FluentBitConfig`, and selectors other than `matchLabels` | Its routing key decides which namespace's logs it takes |
| Values Fluent Bit may refuse at load, and `$` in a header | One bad value stops the agent on every node; `${...}` reads the agents' environment |

A platform that wants more in a team's pipeline adds ClusterFilters and ClusterOutputs in `fluent`, which the policy
doesn't touch.

## Buffering

With `buffer.type=filesystem`, the default, logs wait for an output on the node's disk, under `/var/lib/fluent-bit`,
so an output that is slow or down, or an agent restart, loses nothing that fits: each platform output holds up to
`buffer.outputLimit` per node, and retries until it takes them. With `memory`, they wait in each agent, which pauses
reading the node's logs when full, and an output gives up on a chunk after Fluent Bit's one retry.

A team's sinks are held in the agents' memory either way, in a buffer of their own, so a team's sink that is down
holds up neither the platform's outputs nor another team's.

## Known limitations

- A team's sinks take its whole namespace's logs, not one component's (Fluent Operator processors are rendered for
  ClusterOutputs only).
- A header can't hold a credential, for the platform's outputs or a team's.
- The `fluent-bit-credentials` step reads the credentials Secret on the hub only.
- The operator reports nothing on a team's objects. A sink with a missing Secret is skipped, and named in the
  operator's log.
- Adding a namespace to an output's `namespaces` follows the container log's file name, so it covers pods'
  logs, not the nodes'.

## Uninstall

```shell
vela addon disable fluent-bit
```

Delete the Applications using the `pipeline` component and the `logs` trait first. Disabling removes the agents,
then the operator, the platform's outputs and filters, and the admission policy. The Fluent Bit CRDs stay.

The operator removes a finalizer from the agents' `FluentBit` as it goes. Should the operator be gone first, as when
its release is uninstalled by hand, the `FluentBit` and the agents stay until the finalizer is released:

```shell
kubectl -n fluent patch fluentbit fluent-bit --type merge -p '{"metadata":{"finalizers":null}}'
```
