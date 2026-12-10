---
title: ClickHouse
---

The ClickHouse addon installs [ClickHouse's operator](https://clickhouse.com/docs/clickhouse-operator/overview), and gives
Applications a component for a ClickHouse cluster of their own. The [clickstack addon](/addons/catalog/clickstack), the
platform's logs in ClickHouse, runs on it too.

Version 2.0.0 replaces 1.x, which ran the Altinity operator. See [Upgrading from 1.x](./upgrading.md).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable clickhouse
```

This installs the operator's chart `0.0.8` from `oci://ghcr.io/clickhouse/clickhouse-operator-helm` into the `clickhouse`
namespace, with its CRDs, `ClickHouseCluster` and `KeeperCluster`. The operator watches every namespace. Its admission
webhook is off, since it needs cert-manager; the operator still refuses a cluster it can't run, on the cluster's status.
Check it is running:

```shell
vela status addon-clickhouse -n vela-system
```

The addon needs KubeVela 1.12 or later. The `clickhouse` namespace can't be changed: addons that run ClickHouse let the
operator in past their network policies by it.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/clickhouse/parameters) page. For a
chart setting with no parameter, the hidden `values` parameter passes the
[chart values](https://github.com/ClickHouse/clickhouse-operator/blob/main/dist/chart/values.yaml) as they are, and
overrides what the parameters set. Nothing checks them, so use it at your own risk.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a HelmRelease, and needs the fluxcd addon 4.0.0 or later. `installWith=argo`
installs it as an Argo CD Application, and needs the argocd addon 1.0.0 or later. See
[Already running](./already-running.md) for taking over an operator installed another way.

### With the operator already installed

Where ClickHouse's operator already runs on the cluster, installed some other way, enable the addon with
`chartInstall=false`. It installs the `cluster` component alone and leaves the operator where it is:

```shell
vela addon enable clickhouse chartInstall=false
```

The component needs ClickHouse's own operator, 0.0.8 or later, watching the Application's namespace. The Altinity
operator serves different kinds, so it can't run the component's clusters.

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

## From another Application

The `clickhouse/v1alpha1/connection` source reads a cluster another Application made, such as a platform's shared one, so
a team's components take its address from it rather than having it typed in:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: dashboards
  namespace: team-a
  annotations: {app.oam.dev/cel-expressions: "true"}
spec:
  sources:
    - name: events
      type: clickhouse/v1alpha1/connection
      properties:
        name: events
        namespace: shop
  components:
    - name: dashboards
      type: webservice
      properties:
        image: ghcr.io/example/dashboards:1.0.0
        env:
          - name: CLICKHOUSE_URL
            value: 'http://$(source.events.host):$(source.events.http)'
```

It gives the cluster's `host`, its `http` and `native` ports, its `version`, and `ready`. It reads no passwords: give the
team a user of its own, in a Secret in its own namespace. It caches for five minutes and keeps serving the last good read
if the cluster can't be read. Under KubeVela's authentication, it reads as the Application's user, who needs `get` on
`clickhouseclusters.clickhouse.com` in the cluster's namespace.

## Disabling

`vela addon disable clickhouse` uninstalls the operator, and is refused while an Application still uses
`clickhouse/v1alpha1/cluster`, 1.x's `clickhouse` component, or the clickstack addon. The CRDs stay, and so does every
cluster in them, with its volumes; with no operator they are left as they are until it comes back.
