---
title: node-exporter
---

The node-exporter addon runs the Prometheus [node exporter](https://github.com/prometheus/node_exporter) on every node
of each cluster it targets: CPU, memory, disk, filesystem and network figures for the nodes themselves, the series
behind every "Node Exporter" dashboard. It installs the `prometheus-node-exporter` chart from the Prometheus
community, and something else does the scraping: a Prometheus, an agent shipping to one, or a managed service.

## With the prometheus addon

**Where the [prometheus addon](/addons/catalog/prometheus/) runs, you don't need this one.** prometheus bundles the same
exporter (its `nodeExporter` parameter, on by default), wired into its own rules and dashboards. This addon is for
clusters that need the node figures without a Prometheus of their own:

- spokes shipping metrics to a hub with an agent, such as the alloy addon's `metrics`;
- clusters read by a managed Prometheus, an OpenTelemetry collector's Prometheus receiver, or anything else that reads
  ServiceMonitors or `prometheus.io` annotations;
- clusters scraped by the older `prometheus-server` addon.

The two can't share a cluster as they stand. Both run the exporter on the node's own network, on port 9100, and two
DaemonSets can't take one port on a node: the second sits `Pending` on every node. So before it installs anything,
on every install, upgrade and parameter change, the addon checks each cluster it targets and refuses where another
DaemonSet already holds the port. The check is a short-lived Job of `ghcr.io/kubevela/addon-migrate` on each cluster,
whose account may only list DaemonSets; the addon removes it, and its access, once it has passed. A refusal shows in
`vela status` as the `guard` step not being healthy, and the reason is in the Job's log:

```shell
kubectl -n vela-system logs -l app.oam.dev/name=addon-node-exporter,batch.kubernetes.io/job-name --tail=3
```

```
migrate: port-check refused: this cluster already runs a DaemonSet on host port 9100:
monitoring/prometheus-prometheus-node-exporter. Nothing was changed. If it is the prometheus addon's node exporter,
turn nodeExporter off on the prometheus addon here; or leave this cluster out of clusters, or set port to one that's free
```

The Job keeps retrying, so once the other exporter is off, the install carries on by itself.

The way round is to split the clusters between them: prometheus where it runs, this addon everywhere else.

```shell
vela addon enable prometheus --clusters=local
vela addon enable node-exporter --clusters=spoke-eu,spoke-us
```

`port` moves this addon's exporter to another port, if you do want both on one cluster, but then the same series are
scraped twice under two jobs, so dashboards that sum over nodes count each node twice. Turning `nodeExporter` off on
prometheus and running this addon with `monitoring=true` there instead gives prometheus's rules and dashboards the
same series under the same job.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable node-exporter
```

That runs the exporter on every node of every cluster, the hub and each one joined to it, in `o11y-system`, as a
DaemonSet and a Service both named `node-exporter`, so `node-exporter.o11y-system:9100` answers on each cluster. It
tolerates every taint, so control-plane and dedicated nodes are measured too. To keep it to some clusters, name them:

```shell
vela addon enable node-exporter --clusters=spoke-eu,spoke-us
```

A cluster joined later gets the exporter at the next upgrade or parameter change of the addon, when the addon checks
its port there too.

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. It installs chart `6.0.1` (node_exporter 1.13.1)
by default; `version` takes another 6.x chart or a range within major 6.

## Scraping it

The exporter only exposes the figures. How they're scraped is `monitoring`, one or the other, never both, so a
Prometheus that reads both never scrapes a node twice:

| `monitoring` | The Service carries | Read by |
| --- | --- | --- |
| `false`, the default | `prometheus.io/scrape: "true"`, `prometheus.io/port: "9100"`, `prometheus.io/path: /metrics` | a Prometheus with the usual `kubernetes-service-endpoints` scrape job, such as the `prometheus-server` addon's, or an agent that reads the annotations |
| `true` | no annotations; a ServiceMonitor `node-exporter` selects it | the Prometheus operator (the prometheus addon), or an agent that reads ServiceMonitors |

```shell
vela addon enable node-exporter monitoring=true
```

A ServiceMonitor needs the Prometheus operator's CRDs (`monitoring.coreos.com`) on every cluster the addon targets,
or the install fails there. The prometheus addon installs them where it runs; on a spoke with only an agent, nothing
does yet, so use the annotations there unless you've installed the CRDs yourself.

On a ServiceMonitor, every series carries `job="node-exporter"`, as kube-prometheus-stack names it, so its Node Exporter
dashboards and alerting rules read these series as they are. With the annotations, the job is whatever the scraper's
own configuration names it.

## A hub and its spokes

The layout this addon is for: a hub that stores the metrics, and spokes that only run exporters and an agent shipping
to it.

```
 hub (local)                                    spoke-eu, spoke-us
 +----------------------------------+           +----------------------------------------+
 | prometheus  clusters=local       |           | node-exporter       clusters=spoke-*   |
 |   (bundles both exporters)       | <-------- | kube-state-metrics  clusters=spoke-*   |
 | thanos (Receive)                 |  remote   | alloy metrics.url=<thanos receive>     |
 +----------------------------------+  write    +----------------------------------------+
```

```shell
vela addon enable prometheus --clusters=local
vela addon enable node-exporter --clusters=spoke-eu,spoke-us
vela addon enable kube-state-metrics --clusters=spoke-eu,spoke-us
```

## The host network

The exporter runs on each node's own network, as upstream runs it, so its network figures are the node's interfaces.
That has two costs worth knowing:

- Port 9100 answers on every node's address, to anyone who can reach the node. The figures say a lot about a node and
  nothing about what runs on it, but if that's still too much, put kube-rbac-proxy in front through `values`
  (`kubeRBACProxy.enabled`), or a NetworkPolicy your CNI applies to host-network pods.
- The namespace needs the `privileged` Pod Security level where a cluster enforces one by default, as the exporter
  mounts the host's root, `/proc` and `/sys` read-only and shares its process namespace:

  ```shell
  kubectl label namespace o11y-system pod-security.kubernetes.io/enforce=privileged
  ```

`hostNetwork=false` runs it on the pod network instead: no port is taken on the nodes, and nothing to clash with, but
the network figures are then the pod's own interfaces, not the node's.

## Extra collectors

`args` adds node_exporter flags after the chart's own, such as a collector that's off by default:

```shell
vela addon enable node-exporter 'args=--collector.systemd,--collector.processes'
```

To change the chart's own flags (the filesystem and mount points it leaves out), set `values.defaultArgs`.

## Values

The parameters cover what people usually change. Anything else in the chart's
[values for 6.0.1](https://github.com/prometheus-community/helm-charts/blob/prometheus-node-exporter-6.0.1/charts/prometheus-node-exporter/values.yaml)
goes in `values`, which wins over what the parameters set. Nothing checks it, so it's at your own risk:

```shell
vela addon enable node-exporter values.kubeRBACProxy.enabled=true
```

## Already running node-exporter

If node-exporter is already installed with Helm, or by your own Argo CD Application or Flux HelmRelease, see
[Already running node-exporter?](/addons/catalog/node-exporter/already-running) for how the addon takes it on. One
installed by the prometheus addon is the port clash above.

## Upgrading from 0.3.0

The upgrade from the released 0.3.0 runs in place, keeping the same names and namespace. See
[Upgrading](/addons/catalog/node-exporter/upgrading).

## Disable

```shell
vela addon disable node-exporter
```

That uninstalls the exporter from every cluster it ran on. The `o11y-system` namespace stays, as the grafana and loki
addons may share it; delete it yourself once nothing else uses it.
