---
title: Alloy
---

The Alloy addon runs [Grafana Alloy](https://grafana.com/oss/alloy-opentelemetry-collector/) on every node as the
platform's telemetry agent. A platform team enables it with the platform's sinks; app teams opt their own pods in with a
trait, and never write a pipeline or name a sink.

| Signal | What Alloy does | Where it goes | Switched on with |
| --- | --- | --- | --- |
| Pod logs | Tails every pod's log files on its node, or only the components that ask | Loki | `logs.collect` (`all` by default) |
| Kubernetes events | Watches every event on the cluster | Loki | `events` |
| Traces | Takes OTLP from the apps on its node and adds their pod's Kubernetes attributes | Tempo, Jaeger or any OTLP endpoint | `traces` |
| Profiles | Pulls pprof from the pods that ask | Pyroscope | `profiles` |
| Metrics | Scrapes every ServiceMonitor and PodMonitor | A central Prometheus, by remote write | `metrics` |

The definitions are the `v1alpha1` API line of the `alloy` crate, so an Application names each one in full, as
`alloy/v1alpha1/pod-logs`. See [Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's
definitions are named.

| Definition | Type | What it is | Installed with |
| --- | --- | --- | --- |
| [`alloy/v1alpha1/pod-logs`](/addons/catalog/alloy/definitions/alloy-v1alpha1-pod-logs) | Trait | Sends a component's logs to Loki | `logs.collect=selected` |
| [`alloy/v1alpha1/otlp`](/addons/catalog/alloy/definitions/alloy-v1alpha1-otlp) | Trait | Points a component's OpenTelemetry SDK at the Alloy on its node | `traces` |
| [`alloy/v1alpha1/profiles`](/addons/catalog/alloy/definitions/alloy-v1alpha1-profiles) | Trait | Has Alloy pull a component's pprof profiles | `profiles` |

Each trait is only installed while the addon runs the pipeline that reads it, so an app can't ask for something nothing
collects. Switching a pipeline off later keeps a trait Applications still use, marked deprecated, until they drop it.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable alloy
```

This installs Grafana's `alloy` chart `1.16.1` (Alloy v1.22.1) from `https://grafana.github.io/helm-charts` into the
`alloy` namespace, on every cluster, or the ones `clusters` names, as a DaemonSet called `alloy`. Out of the box it
sends every pod's logs to the [loki addon](/addons/catalog/loki) at
`http://loki.o11y-system:3100/loki/api/v1/push`. Check it's running:

```shell
vela status addon-alloy -n vela-system
kubectl -n alloy get pods
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.25 or later. Every config it runs is generated from the
parameters below; the Alloy UI shows it as a graph, on port 12345 of any Alloy pod:

```shell
kubectl -n alloy port-forward ds/alloy 12345
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/alloy/parameters) page. For a chart
setting with no parameter, the hidden `values` parameter passes the
[chart values](https://github.com/grafana/alloy/blob/main/operations/helm/charts/alloy/values.yaml) as they are, keyed
by release (`alloy`, or `alloy-events` with `events` on), and overrides what the parameters set. Nothing checks them, so
use it at your own risk. `values.alloy.alloy.configMap.content` replaces the generated config whole: the way to run an
Alloy config of your own, but the addon's parameters stop meaning anything once you do.

### Chart version

`version` takes an exact chart version, `1.16.1` by default, at `1.5.0` (Alloy v1.12.0) or later. A range is refused:
the addon applies the chart's `PodLogs` CRD from that release itself, in a Job ahead of the chart, so the CRD moves
with every upgrade, which Helm never does for a chart's `crds/`. Where the clusters can't reach GitHub, `crdsURL` points
the Job at a mirror. Going back to an older chart is refused: each node's log positions and write-ahead log were
written by the newer Alloy.

### Installing with Flux or Argo CD

`installWith=flux` installs the charts through Flux `HelmRelease`s (Flux 2.3 or later), and `installWith=argo` through
Argo CD `Application`s. The releases keep their names and namespace whichever installer you pick. Choosing `flux` makes
the addon depend on the fluxcd addon 4.0.0 or later, and `argo` on the argocd addon 1.0.0 or later (both in the
experimental registry for now), which `vela addon enable` installs first if they are missing.

## Pod logs

`logs.collect` decides whose logs Alloy sends to Loki:

| `logs.collect` | Alloy sends | How |
| --- | --- | --- |
| `all` (default) | Every pod's logs, on every node | Tails `/var/log/pods` on its own node |
| `selected` | Only the components with the [`pod-logs` trait](/addons/catalog/alloy/definitions/alloy-v1alpha1-pod-logs) | Reads them through the Kubernetes API, shared out between the agents |
| `off` | No pod logs | Nothing: events, traces, profiles and metrics still run |

Every line carries `namespace`, `pod`, `container`, `app` (the KubeVela Application) and `job`, which is the
namespace and the component's name, such as `team-web/shop`. Alloy sets the first four from the pod itself, so no
trait or `PodLogs` object can put a line in another namespace's name, and a `PodLogs` object only ever reads pods in its
own namespace, whatever its `namespaceSelector` says.

```shell
vela addon enable alloy logs.collect=selected
```

To tail the files, Alloy runs as root on each node, with every Linux capability dropped: the kubelet keeps pod logs
readable by root alone. It keeps its place in each file in `/var/lib/alloy-<namespace>` on the node, so a restart
neither loses lines nor sends them twice. That directory is left on each node when the addon is disabled.

### The Loki to send to

`logs.loki.url` is Loki's push URL. `logs.loki.tenantID` sends `X-Scope-OrgID`, for a Loki with more than one tenant,
and `logs.loki.auth` signs in, from the [credentials Secret](#credentials).

The loki addon keeps logs per namespace by a label, `retention.namespaceLabel`, which is `vector_namespace` by default.
Set `logs.namespaceLabel` on this addon to the same, so its retention reads Alloy's lines:

```shell
vela addon enable alloy logs.namespaceLabel=vector_namespace
```

### Beside the vector addon

One log tailer per cluster. While the [vector addon](/addons/catalog/vector) is enabled, enabling this one with
`logs.collect` at `all` or `selected` is refused, naming `logs.collect=off`:

```shell
vela addon enable alloy logs.collect=off events=true traces.url=tempo.tempo:4317
```

Alloy then still does everything else. The check can only see that the vector addon is enabled, not which source it
runs, so it refuses even where vector takes its logs from the Datadog Agent.

## Kubernetes events

`events=true` adds a second release, `alloy-events`: one replica watching every event on the cluster and sending it to
`logs.loki` as JSON, with `job="kubernetes-events"` and the event's `namespace`. It runs whatever `logs.collect` says.

```shell
vela addon enable alloy events=true
```

The loki addon sends the hub's events itself, with its own `events` parameter, on by default. Where both are on, every
event on that cluster lands twice: turn the loki addon's off once this addon's covers the hub.

## Traces

`traces` opens an OTLP endpoint on every node, on port 4317 (gRPC) and 4318 (HTTP), and forwards what arrives to
`traces.url`. Alloy adds each span's pod, namespace, workload and node, found by the address the span came from. Apps
reach it at `alloy.alloy:4317`, and Kubernetes keeps that on the app's own node.

```shell
vela addon enable alloy traces.url=tempo.tempo:4317 traces.insecure=true
```

| Field | Takes |
| --- | --- |
| `url` | The OTLP endpoint: `host:port` over gRPC, a URL over HTTP. Tempo, Jaeger v2 and any OpenTelemetry Collector take it |
| `protocol` | `grpc` (default) or `http` |
| `insecure` | No TLS, as to a collector in the cluster |
| `auth` | `none`, `basic` or `bearer`, from the [credentials Secret](#credentials) |

An app with an OpenTelemetry SDK points at Alloy with the
[`otlp` trait](/addons/catalog/alloy/definitions/alloy-v1alpha1-otlp). One without uses the opentelemetry-operator
addon's `auto-instrument`, with its `instrumentation` component's endpoint at `http://alloy.alloy:4318`.

A node Alloy can't run on has no endpoint, so its apps' traces go nowhere: give `tolerations` for every node pool kept
for something.

## Profiles

`profiles` has Alloy pull pprof profiles from the pods on its node that the
[`profiles` trait](/addons/catalog/alloy/definitions/alloy-v1alpha1-profiles) marks, and push them to Pyroscope.

```shell
vela addon enable alloy profiles.url=http://pyroscope.pyroscope:4040
```

Each app shows in Pyroscope as `service_name` of its namespace and component, such as `team-web/checkout`.

## Metrics

`metrics` scrapes every ServiceMonitor and PodMonitor on the cluster, sharing the targets out between the agents, and
remote-writes the samples to `metrics.url`. It suits a cluster that runs no Prometheus of its own, sending to a central
one: where the prometheus addon runs too, both scrape every target. It reads the Prometheus operator's CRDs, so they
must be on the cluster, and the Prometheus it writes to must have its remote write receiver on.

```shell
vela addon enable alloy metrics.url=http://prometheus.example.com/api/v1/write metrics.auth=bearer
```

## Credentials

Each sink's `auth` reads one Secret in the Alloy namespace, `alloy-sink-credentials` (or `credentialsSecret`), by key:

| `auth` | Keys |
| --- | --- |
| `basic` | `<sink>-username`, `<sink>-password` |
| `bearer` | `<sink>-token` |

where `<sink>` is `loki`, `traces`, `profiles` or `metrics`. Enabling the addon doesn't wait for the Secret, so it can be
made before or after:

```shell
kubectl -n alloy create secret generic alloy-sink-credentials \
  --from-literal=loki-username=platform --from-literal=loki-password=...
```

Alloy reads it as its pods start, so after making or changing it, restart them:
`kubectl -n alloy rollout restart ds/alloy`. Once the addon is enabled, its Alloy Sink Credentials Config template
writes the same Secret, on VelaUX's Configs page or from the CLI. Name the Config `alloy-sink-credentials`:

```shell
vela config create alloy-sink-credentials -t alloy-sink-credentials 'credentials.loki-username=platform' 'credentials.loki-password=...'
vela config distribute alloy-sink-credentials -t local/alloy
```

## Clusters

Every signal carries `cluster`, the name of the cluster it came from, where Alloy knows it. With `clusters` naming
them, the addon writes each one's name into a ConfigMap, `alloy-cluster`, in the Alloy namespace there, ahead of the
charts. With `clusters` empty, it runs everywhere and labels nothing, until you make the ConfigMap on each cluster:

```shell
kubectl -n alloy create configmap alloy-cluster --from-literal=name=eu-1
kubectl -n alloy rollout restart ds/alloy
```

## Pods

`resources`, `nodeSelector`, `tolerations`, `affinity` and `priorityClassName` set the DaemonSet's pods (and the
`alloy-events` pod, which keeps a small request of its own). A node Alloy doesn't run on has no logs, profiles or OTLP
endpoint, so check the DaemonSet covers every node: `kubectl -n alloy get ds alloy`. `system-node-critical` as
`priorityClassName` keeps it from being evicted first. `imageRegistry` and `imagePullSecrets` pull Alloy and its config
reloader from a mirror.

`monitoring=true` adds a ServiceMonitor for Alloy's own metrics, for the prometheus addon.

## Disable

```shell
vela addon disable alloy
```

KubeVela refuses while an Application still uses one of the traits. Disabling uninstalls the releases and the traits,
and leaves:

- the `podlogs.monitoring.grafana.com` CRD, and every `PodLogs` in it. `kubectl delete crd podlogs.monitoring.grafana.com`
  removes them;
- each node's `/var/lib/alloy-<namespace>`, its log positions and write-ahead log;
- the namespace, when the addon made the `alloy-cluster` ConfigMaps, as another addon may share it.
