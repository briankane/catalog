---
title: ClickHouse
---

The ClickHouse addon runs [ClickHouse](https://clickhouse.com) on ClickHouse's own operator, for two things:

| For | What it installs | Section |
| --- | --- | --- |
| The platform's logs | [ClickStack](https://clickhouse.com/docs/use-cases/observability/clickstack), ClickHouse's observability stack: ClickHouse stores the logs, compressed and columnar, and HyperDX searches them | [Logs](#logs) |
| An Application's own database | Nothing more: the Application asks for a cluster with the `clickhouse/v1alpha1/cluster` component | [An Application's own ClickHouse](#an-applications-own-clickhouse) |

For the logs, it pairs with the [vector addon](/addons/catalog/vector), whose relay sends logs to it, and gives each
team a view of its own that shows its own namespace's logs and nobody else's:

| Who | Gets | Sees |
| --- | --- | --- |
| The platform team | ClickHouse, an OpenTelemetry collector, and the platform's HyperDX | Every log the relay sends |
| A team named in `teamViews` | A HyperDX of its own, signed in to with its own owner | Logs from its namespace alone |

Logs are kept for `retention`, 30 days by default, then ClickHouse drops them.

Version 2.0.0 replaces 1.x, which ran the Altinity operator. See [Upgrading from 1.x](./upgrading.md).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable clickhouse
```

This installs two charts from `https://clickhouse.github.io/ClickStack-helm-charts` into the `clickstack` namespace:
`clickstack-operators` `1.1.1` (the ClickHouse and MongoDB operators, with their CRDs), then `clickstack` `3.9.0`
(ClickHouse and its Keeper, MongoDB for HyperDX's own data, the collector and HyperDX). Check it is running:

```shell
vela status addon-clickhouse -n vela-system
```

The addon needs KubeVela 1.12 or later. Everything it installs goes in the `clickstack` namespace, which can't be
changed: the vector addon's sinks and the addon's network policies name it.

For Applications' own clusters alone, without ClickStack, set `logs=false`. Only the operators chart installs then.

```shell
vela addon enable clickhouse logs=false
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/clickstack/parameters) page. For a
chart setting with no parameter, the hidden `values` parameter passes the
[chart values](https://github.com/ClickHouse/ClickStack-helm-charts/blob/main/charts/clickstack/values.yaml) as they
are, keyed by chart (`clickstack-operators`, `clickstack`), and overrides what the parameters set. Nothing checks them,
so use it at your own risk.

### Installing with Flux or Argo CD

`installWith=flux` installs both charts as HelmReleases, and needs the fluxcd addon 4.0.0 or later. `installWith=argo`
installs them as Argo CD Applications, and needs the argocd addon 1.0.0 or later. See
[Already running](./already-running.md) for taking over a ClickStack installed another way.

## Logs

### Passwords

ClickStack's internal passwords, and the sign-in of the owner of the platform's HyperDX, live in one Secret in
`vela-system`, `clickstack-credentials` (or the one `credentialsSecret` names):

| Key | What it is |
| --- | --- |
| `api-key` | HyperDX's ingestion key, which the collector asks for on OTLP |
| `clickhouse-password` | ClickHouse's `otelcollector` user, which writes logs: the collector's, and the vector addon's `clickhouse` sink's |
| `clickhouse-app-password` | ClickHouse's `app` user, which the platform's HyperDX reads with |
| `mongodb-password` | MongoDB's `hyperdx` user |
| `owner-email`, `owner-password` | The owner of the platform's HyperDX |

When the Secret is missing, the addon makes it with random passwords, and `owner-email` from `ownerEmail`. To set your
own, make it before enabling the addon, by hand, as a Config, or with External Secrets writing it into `vela-system`:

```shell
kubectl -n vela-system create secret generic clickstack-credentials \
  --from-literal=api-key="$(uuidgen)" \
  --from-literal=clickhouse-password=... --from-literal=clickhouse-app-password=... \
  --from-literal=mongodb-password=... \
  --from-literal=owner-email=you@example.com --from-literal=owner-password=...
```

A Secret missing one of the keys holds the install until it is added; the `clickstack-credentials-*` Job in
`vela-system` says which. The owner's password must meet HyperDX's rules: 12 characters or more, upper and lower case,
a number, and one of `!@#$%^&*(),.?":{}|<>;-+=`.

Read a password the addon made with:

```shell
kubectl -n vela-system get secret clickstack-credentials -o jsonpath='{.data.owner-password}' | base64 -d
```

#### How they reach ClickStack

ClickStack's chart takes its passwords only as Helm values. A Job in `vela-system` turns the Secret into
`clickstack-values`, the passwords as chart values, beside it. The vela installer and Flux read that with `valuesFrom`,
and pick up a change to it on their next reconcile. Argo CD can't read Helm values from a Secret, so on Argo CD the
addon's workflow reads `clickstack-values` and writes the chart's whole values into its Argo CD Application.

After changing a password, run the Job again: delete it, then restart the addon's workflow.

```shell
kubectl -n vela-system delete $(kubectl -n vela-system get jobs -o name | grep clickstack-credentials)
vela workflow restart addon-clickhouse -n vela-system
```

#### What else holds them

Helm values go where Helm's installer puts them, and the addon can't change that:

| Installer | Where the passwords also sit |
| --- | --- |
| vela | The addon's ResourceTracker, which records every object the chart renders in full, the chart's Secrets and `ClickHouseCluster` among them; and Helm's release Secret in `clickstack` |
| Flux | Helm's release Secret in `clickstack` |
| Argo CD | The Argo CD Application in `argocd`, and the addon's ResourceTracker, which records it |

Anyone who can read those can read the passwords. ResourceTrackers are cluster-scoped, so keep `get` on
`resourcetrackers.core.oam.dev` to the platform team.

### Sending logs to it

The vector addon sends to ClickStack from its relay, in either of two ways. Both write the same columns, so the HyperDX
search works the same either way.

| Sink type | Path | Needs |
| --- | --- | --- |
| `opentelemetry` | OTLP to ClickStack's collector, which writes `otel_logs` | `api-key` |
| `clickhouse` | Straight into ClickHouse's `otel_logs`, no collector | `otelcollector` and `clickhouse-password` |

The `opentelemetry` sink is the one to start with: the collector owns the table layout across ClickStack's upgrades.
Put the keys the sinks read into the vector addon's `vector-sink-credentials` Secret, then name the sinks:

```shell
kubectl -n vector create secret generic vector-sink-credentials \
  --from-literal=clickstack-key="$(kubectl -n vela-system get secret clickstack-credentials -o jsonpath='{.data.api-key}' | base64 -d)"
vela addon enable vector 'sinks[0].name=clickstack' 'sinks[0].type=opentelemetry' \
  'sinks[0].endpoint=http://clickstack-otel-collector.clickstack:4318' 'sinks[0].credentials.apiKey=clickstack-key'
```

A team then sends its logs with the [`logs` trait](/addons/catalog/vector#sending-a-components-logs), naming the sink:

```yaml
traits:
  - type: vector/v1alpha1/logs
    properties:
      sinks: [clickstack]
```

Only the `clickstack` namespace and the vector addon's (`vectorNamespace`) reach the collector and ClickHouse: network
policies refuse every other namespace. A team's own aggregator sends to ClickStack through the relay, with a `platform`
sink, rather than straight to it.

### Team views

HyperDX has one team per instance and no roles: whoever is signed in reads whatever its ClickHouse user can. So a team
view is a HyperDX of its own, reading ClickHouse as a user of its own that a row policy limits to logs from the team's
namespace. Name each team's namespace in `teamViews`:

```shell
vela addon enable clickstack 'teamViews.team-a.frontendURL=https://logs.team-a.example.com'
```

![A team's view, showing its own logs alone](./team-view.png)

For each, the addon makes:

| Object | Where | What it does |
| --- | --- | --- |
| ClickHouse user `team_a` | ClickHouse | Reads `otel_logs` alone, limited to rows whose `k8s.namespace.name` is `team-a`. The other tables, the attribute rollups among them, are refused: they carry no namespace to filter on |
| MongoDB user and database `clickstack-team-team-a` | The platform's MongoDB | HyperDX's own data for the view: its users, saved searches, dashboards |
| Deployment and Service `clickstack-team-team-a` | `clickstack` | The view's HyperDX, on port 3000 |
| Secret `clickstack-team-team-a` | `vela-system` | The view's passwords and owner sign-in: `api-key`, `clickhouse-password`, `mongodb-password`, `owner-email`, `owner-password`. Made with random values when missing, `owner-email` as `owner@team-a.clickstack.local` |

Hand the owner's email and password to the team; others join by the owner's invite. A view costs about 0.3 GiB of
memory.

The view filters on the namespace the vector addon records for each log. Its node agents take that from the log file's
path, which a team can't change. A team's own aggregator stamps its own namespace, so a team could send logs that
appear in another team's view. Nothing is read across teams that way; the gap is who a log is attributed to.

### Owners

Whoever signs up first on a fresh HyperDX owns it, and HyperDX has no setting to stop that. So as soon as each HyperDX
answers, a Job in `vela-system` signs its owner up from the owner keys of its Secret: the platform's from
`clickstack-credentials`, each team's from its own. A HyperDX that has an owner already is left as it is.

### Size

ClickStack idles at about 1.4 GiB of memory: ClickHouse about 0.5 GiB (it asks for `clickhouse.memory`, 2 GiB by
default), HyperDX 0.35 GiB, MongoDB 0.15 GiB, the collector 0.15 GiB, Keeper 0.1 GiB and the operators 0.05 GiB. Size
ClickHouse's data volume, `clickhouse.storage`, for `retention` days of logs: ClickHouse often compresses logs ten
times or more.

## An Application's own ClickHouse

The `clickhouse/v1alpha1/cluster` component makes a ClickHouse cluster in the Application's namespace, with the
Keeper it coordinates its replicas through. The default user's password comes from a Secret in the same namespace,
which you make first:

```shell
kubectl -n shop create secret generic events-password --from-literal=password='...'
```

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: events
  namespace: shop
spec:
  components:
    - name: events
      type: clickhouse/v1alpha1/cluster
      properties:
        passwordSecret:
          name: events-password
        storage:
          size: 100Gi
```

That is one replica on one shard, asking for 500m of CPU and 2 GiB of memory, with a single Keeper. `replicas`, `shards`,
`cpu`, `memory`, `storage.class`, `keeper.replicas` (1, 3 or 5) and `version` (the ClickHouse image tag) change that.
Every parameter is on the [Parameters](/addons/catalog/clickhouse/parameters) page.

The component is healthy once ClickHouse and its Keeper both report Ready. Its details name where to connect:

```shell
vela status events -n shop --detail
```

| Detail | Example |
| --- | --- |
| `host` | `events-clickhouse-headless.shop` |
| `http` | `8123` |
| `native` | `9000` |
| `version` | `26.11.15.10` |

### The cluster's own keys

The operator keeps the cluster's own keys beside the password, adding them to the password Secret: Keeper's identity,
the interserver password and others. Its volumes outlive the Application, and so must these keys: a cluster made again on
the same volumes has to show its Keeper the identity it had before. So keep the Secret while you keep the volumes. To
keep the keys apart from the password, name a Secret of their own with `keysSecret`; the operator fills it in.

If External Secrets writes the password Secret, set its `creationPolicy` to `Merge`, so it leaves the operator's keys
alone.

## Disabling

`vela addon disable clickhouse` uninstalls the charts, and is refused while an Application still uses
`clickhouse/v1alpha1/cluster` or 1.x's `clickhouse` component. The CRDs stay, and so do the data volumes in
`clickstack`, the `clickstack-clickhouse-keys` Secret there (the operator's keys, which Keeper's volume needs), and the
Secrets in `vela-system`, so enabling it again picks up where it left off. Delete the `clickstack` namespace, and the
`clickstack-*` Secrets in `vela-system`, to start over.
