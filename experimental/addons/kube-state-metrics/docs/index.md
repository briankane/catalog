---
title: kube-state-metrics
---

The kube-state-metrics addon runs [kube-state-metrics](https://github.com/kubernetes/kube-state-metrics) on each
cluster it targets: it watches the Kubernetes API and turns the state of what's there into metrics, such as how many
replicas a Deployment wants and has, which pods are waiting and why, and when a Job last finished. It installs the
`kube-state-metrics` chart from the Prometheus community, and something else does the scraping: a Prometheus, an agent
shipping to one, or a managed service.

## With the prometheus addon

**Where the [prometheus addon](/addons/catalog/prometheus/) runs, you don't need this one.** prometheus bundles
kube-state-metrics (its `kubeStateMetrics` parameter, on by default), wired into its own rules and dashboards. This addon
is for clusters that need these metrics without a Prometheus of their own:

- spokes shipping metrics to a hub with an agent, such as the alloy addon's `metrics`;
- clusters read by a managed Prometheus, an OpenTelemetry collector's Prometheus receiver, or anything else that reads
  ServiceMonitors or `prometheus.io` annotations;
- clusters scraped by the older `prometheus-server` addon.

Nothing stops both running on one cluster, but don't: a Prometheus that scrapes both stores every `kube_*` series
twice under the same job, and every `sum()` over them, dashboards included, comes out doubled. Split the clusters
between them instead, prometheus where it runs and this addon everywhere else:

```shell
vela addon enable prometheus --clusters=local
vela addon enable kube-state-metrics --clusters=spoke-eu,spoke-us
```

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kube-state-metrics
```

That runs kube-state-metrics on every cluster, the hub and each one joined to it, in `o11y-system`, as a Deployment and
a Service both named `kube-state-metrics`, so `kube-state-metrics.o11y-system:8080` answers on each cluster. To keep it
to some clusters, name them:

```shell
vela addon enable kube-state-metrics --clusters=spoke-eu,spoke-us
```

A cluster joined later gets it at the next upgrade or parameter change of the addon.

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. It installs chart `9.2.0` (kube-state-metrics
2.21.0) by default; `version` takes another 9.x chart or a range within major 9.

## Scraping it

How the metrics are scraped is `monitoring`, one or the other, never both, so a Prometheus that reads both never
scrapes them twice:

| `monitoring` | The Service carries | Read by |
| --- | --- | --- |
| `false`, the default | `prometheus.io/scrape: "true"`, `prometheus.io/port: "8080"`, `prometheus.io/path: /metrics` | a Prometheus with the usual `kubernetes-service-endpoints` scrape job, such as the `prometheus-server` addon's, or an agent that reads the annotations |
| `true` | no annotations; a ServiceMonitor `kube-state-metrics` selects it | the Prometheus operator (the prometheus addon), or an agent that reads ServiceMonitors |

```shell
vela addon enable kube-state-metrics monitoring=true
```

A ServiceMonitor needs the Prometheus operator's CRDs (`monitoring.coreos.com`) on every cluster the addon targets,
or the install fails there. The prometheus addon installs them where it runs; on a spoke with only an agent, nothing
does yet, so use the annotations there unless you've installed the CRDs yourself.

On a ServiceMonitor, every series carries `job="kube-state-metrics"`, as kube-prometheus-stack names it, and keeps the
`namespace`, `pod` and `container` labels of the object it describes rather than kube-state-metrics' own
(`honorLabels`), so kube-prometheus-stack's Kubernetes dashboards and alerting rules read these series as they are.
With the annotations, the job is whatever the scraper's own configuration names it.

## Applications in the metrics

With `applicationLabels`, on by default, the `kube_<kind>_labels` series of Deployments, StatefulSets, DaemonSets,
Jobs, CronJobs and Pods carry the KubeVela labels each object has, `app.oam.dev/name`, `app.oam.dev/namespace` and
`app.oam.dev/component`, as `label_app_oam_dev_name` and so on. Join on them to pick out one Application's workloads:

```promql
kube_deployment_status_replicas_unavailable
  * on (namespace, deployment) group_left (label_app_oam_dev_name)
  kube_deployment_labels{label_app_oam_dev_name="shop"}
```

There's still one series per object either way: each label is one more label on it, not one more series. `labels` adds
your own, per kind, such as a team label on pods and namespaces:

```shell
vela addon enable kube-state-metrics 'labels[0].kind=pods' 'labels[0].names[0]=team'
```

It refuses `*`, which carries every label of every object, and with it every label's cardinality.

## Secrets

kube-state-metrics can export metrics on Secrets too: their type, labels and age, never their values. That's off by
default, because to do it the addon's ServiceAccount must list and watch every Secret, values included, in every
namespace it watches. The chart builds its ClusterRole from the collectors that are on, so with it off there is no
Secrets rule in it at all. Turn it on only if you read those metrics:

```shell
vela addon enable kube-state-metrics secretMetrics=true
```

## Watching some namespaces

`namespaces` keeps it to the namespaces named, for a cluster shared between teams, or one big enough that the whole of
it costs too much memory:

```shell
vela addon enable kube-state-metrics 'namespaces[0]=shop' 'namespaces[1]=payments'
```

Its memory grows with the number of objects it watches. The default requests 64Mi and sets no limit; set one in
`resources` only once you've seen what it uses on your clusters.

## Values

The parameters cover what people usually change. Anything else in the chart's
[values for 9.2.0](https://github.com/prometheus-community/helm-charts/blob/kube-state-metrics-9.2.0/charts/kube-state-metrics/values.yaml)
goes in `values`, which wins over what the parameters set. Nothing checks it, so it's at your own risk. Metrics from
custom resources, such as Applications on a spoke, are the chart's `customResourceState`, through `values`.

## Already running kube-state-metrics

If kube-state-metrics is already installed with Helm, or by your own Argo CD Application or Flux HelmRelease, see
[Already running kube-state-metrics?](/addons/catalog/kube-state-metrics/already-running) for how the addon takes it
on.

## Upgrading from 0.3.1

The released 0.3.1 can't start on a fresh install any more: its image is gone from Docker Hub. The upgrade runs in
place, keeping the same names and namespace. See [Upgrading](/addons/catalog/kube-state-metrics/upgrading).

## Disable

```shell
vela addon disable kube-state-metrics
```

That uninstalls kube-state-metrics, and its ClusterRole, from every cluster it ran on. The `o11y-system` namespace stays,
as the grafana and loki addons may share it; delete it yourself once nothing else uses it.
