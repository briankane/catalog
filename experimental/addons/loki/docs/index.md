---
title: Loki
---

The loki addon installs [Grafana Loki](https://grafana.com/oss/loki/) from the Grafana community's
[chart](https://github.com/grafana-community/helm-charts/tree/main/charts/loki): one Loki for the platform, which
every cluster's log agents send to, the grafana addon reads from, and teams write LogQL alert rules against.

Loki stores logs; it doesn't collect them. The [vector addon](/addons/catalog/vector/) does that, with a `loki` sink
pointing here. Neither addon depends on the other, so enable them in either order.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable loki
```

This installs the `loki` chart `22.0.1` (Loki 3.7.11) from `https://grafana-community.github.io/helm-charts` into
`o11y-system`, on the hub, as one process (Loki's monolithic mode) keeping its logs on a 10Gi volume for 31 days.
It answers at `http://loki.o11y-system:3100`, with no authentication and one tenant. Check it's running:

```shell
vela status addon-loki -n vela-system
kubectl -n o11y-system get pods -l app.kubernetes.io/name=loki
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.25 or later, the chart's floor. `chartInstall=false`
installs no Loki: the `file-logs` trait and the alert rules definition alone, for a Loki you run another way.

`version` takes an exact chart version, or a range within one major, such as `~22.0.0`, from `22.0.0`. The chart cuts
a major every few weeks, so an upgrade to any later version is allowed; going back is refused, as Loki's index and
write-ahead log only move forward.

If Loki is already on the cluster, see [Already running Loki?](/addons/catalog/loki/already-running). Upgrading from
the verified loki addon, 0.3.2? See [Upgrading from 0.3.2](/addons/catalog/loki/upgrading).

## Send logs to it

Enable the vector addon with a platform sink of type `loki`, pointing here:

```shell
vela addon enable vector 'sinks[0].name=loki' 'sinks[0].type=loki' 'sinks[0].endpoint=http://loki.o11y-system:3100'
```

Then send an app's logs with the vector addon's `logs` trait on its component, naming the sink:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: storefront
  namespace: shop
spec:
  components:
    - name: web
      type: webservice
      properties:
        image: nginx:1.29
      traits:
        - type: vector/v1alpha1/logs
          properties:
            sinks: [loki]
```

Each stream carries the label `vector_namespace`, so `{vector_namespace="shop"}` is this app's namespace. The trait
can also parse, filter and sample on the way: see the [vector addon](/addons/catalog/vector/).

The platform's own namespaces have no Application to put a trait on. `platformLogs` sends theirs, on the same enable:
add `'platformLogs.namespaces[0]=vela-system' 'platformLogs.sinks[0]=loki'`.

Log agents on other clusters need to reach the hub's Loki: set `serviceType=LoadBalancer` (or `NodePort`) and give
their sink that address. Loki has no authentication here, so only do that on a network you trust.

## Kubernetes events

The addon keeps the cluster's Kubernetes events in Loki, with no log agent: a small [Grafana
Alloy](https://grafana.com/docs/alloy/latest/) beside Loki watches the API and pushes each event to it, as JSON. They
are `{job="kubernetes-events"}`, and each carries the namespace it happened in as `namespace`, and as the label
per-namespace retention reads (`vector_namespace`, or `retention.namespaceLabel`), so a namespace's events are kept as
long as its logs:

```logql
{job="kubernetes-events", namespace="shop"} | json | type="Warning"
```

Alloy runs wherever Loki does, so `clusters` decides which clusters' events are kept. `events=false` turns it off.

## Read them in Grafana

With the [grafana addon](/addons/catalog/grafana/) enabled, a Loki data source turns up in Grafana by itself: the addon
writes it as a ConfigMap labelled `grafana_datasource`, which Grafana's sidecar loads from any namespace. Turn that off
with `grafanaDatasource=false`.

`monitoring=true` adds a ServiceMonitor and alert rules for Loki's own metrics, and its dashboards for Grafana. It
needs the [prometheus addon](/addons/catalog/prometheus/), or the Prometheus operator's CRDs.

## How long logs are kept

`retention.period` keeps every log line for 744h (31 days) by default. A namespace can be kept for longer or shorter,
by the label the agent puts on its streams:

```shell
vela addon enable loki retention.period=30d 'retention.namespaces[0].namespace=dev' 'retention.namespaces[0].period=24h'
```

`retention.streams` takes any LogQL stream selector, with a priority where several match. Loki deletes expired logs
from its compactor, every ten minutes or so, so a shorter period takes a little while to show on disk.

## Keep the logs in a bucket

By default Loki keeps everything on its volume, which is fine for one replica. `objectStorage` moves it to an
S3-compatible bucket, which more than one replica needs. With the [seaweedfs addon](/addons/catalog/seaweedfs/), make a
bucket in Loki's namespace: the operator writes its access key into the Secret `logs-s3`, under the keys Loki reads by
default.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: loki-bucket
  namespace: o11y-system
spec:
  components:
    - name: logs
      type: seaweedfs/v1alpha1/bucket
      properties:
        cluster:
          name: shared
          namespace: storage
        key:
          secret: logs-s3
```

```shell
vela addon enable loki objectStorage.endpoint=http://shared-s3.storage:8333 objectStorage.bucket=logs \
  objectStorage.secretRef.name=logs-s3 replicas=3
```

On AWS, leave `endpoint` out and set `region`; without `secretRef`, Loki uses its pod's own identity (IAM roles for
service accounts). Credentials only ever come from a Secret by reference, never as a parameter.

Each replica runs on a node of its own, so `replicas=3` needs three nodes.

`caches=true` adds Loki's memcached caches for chunks and query results. They help with a bucket, and need a few GiB of
memory.

## Alert on logs

With `rules` on (the default), apps write LogQL alerts as `loki/v1alpha1/alert-rules` components. Loki's ruler sends
them to `alertmanagerURL`, the prometheus addon's Alertmanager by default:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders
  namespace: shop
spec:
  components:
    - name: orders-log-alerts
      type: loki/v1alpha1/alert-rules
      properties:
        alerts:
          - name: OrdersPanicking
            expr: sum(count_over_time({vector_namespace="shop"} |= "panic" [5m])) > 0
            for: 2m
            severity: critical
            summary: orders is logging panics
```

Each becomes a ConfigMap labelled `loki_rule`, which a sidecar beside Loki loads from any namespace. It reads
ConfigMaps only, never Secrets. Rules see every namespace's logs, as Loki has one tenant, so a rule can count lines
from any namespace.

## A log file, not stdout

Some apps write their logs to a file. The `file-logs` trait adds a Vector sidecar that ships one to Loki:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: legacy
  namespace: shop
spec:
  components:
    - name: legacy
      type: webservice
      properties:
        image: busybox:1.37
        cmd: ["sh", "-c", "while true; do echo \"$(date) hello\" >> /var/log/app/app.log; sleep 5; done"]
      traits:
        - type: file-logs
          properties:
            path: /var/log/app/app.log
```

The file's directory becomes a volume the app and the sidecar share. `endpoint` points it at a Loki elsewhere than
`http://loki.o11y-system:3100`. The trait reports what it set up, not whether the sidecar is sending: check the
`vector-log` container's log for that.

## Values

Everything the parameters don't cover is the chart's: `values` sets any of the
[chart's values](https://github.com/grafana-community/helm-charts/blob/loki-22.0.1/charts/loki/values.yaml) over what the
parameters set. The chart refuses an unknown top-level key, so a typo fails the install rather than being ignored.
Loki's simple scalable mode is gone in Loki 4, and distributed mode is beyond what this addon sets up.

## Disable

```shell
vela addon disable loki
```

This removes Loki and its Services. The volume claim `storage-loki-0` stays, holding the logs, and so does the
namespace. Delete the claim once you're sure:

```shell
kubectl -n o11y-system delete pvc storage-loki-0
```
