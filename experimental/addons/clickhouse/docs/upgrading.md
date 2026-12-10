---
title: Upgrading from 1.x
---

Version 1.x applied the [Altinity operator](https://github.com/Altinity/clickhouse-operator) into `kube-system`, with
a dashboard beside it, and gave Applications a `clickhouse` component that made a `ClickHouseInstallation`. 2.0.0 runs
ClickHouse's own operator instead. The two don't clash, so the upgrade leaves 1.x's running, and every database made
with it keeps running on it:

```shell
vela addon upgrade clickhouse
```

The upgrade orphans what 1.x applied: the Altinity operator, its CRDs and its dashboard stay where they are, no longer
part of the addon. They are yours now; delete them once nothing uses them.

To keep 2.0.0 to Applications' own clusters, without ClickStack and the 1.4 GiB it runs at, upgrade with `logs=false`:

```shell
vela addon upgrade clickhouse logs=false
```

## What changes

| 1.x | 2.0.0 |
| --- | --- |
| The Altinity operator, in `kube-system` | ClickHouse's operator, in `clickstack`. The Altinity operator is left running, released from the addon. |
| The `clickhouse` component, with its password as a parameter | [`clickhouse/v1alpha1/cluster`](./index.md#an-applications-own-clickhouse), with its password in a Secret. The `clickhouse` component still works, as below. |
| The Altinity dashboard, in `kube-system` | Left running, released from the addon. 2.0.0 has no dashboard of its own; ClickStack's HyperDX searches the logs. |
| `name`, `serviceType`, `grafanaDashbord` | Accepted and ignored. |

## Applications using 1.x's component

An Application whose components are `type: clickhouse` keeps working: the upgrade leaves the `clickhouse` definition
installed, and the Altinity operator keeps its `ClickHouseInstallation` running. KubeVela warns on each change to such an
Application that the type is deprecated, since 2.0.0 no longer installs it, and refuses to disable the addon while one
is left.

Nothing moves a 1.x database onto the new operator for you. To move one, make a `clickhouse/v1alpha1/cluster` beside it,
copy the data across with ClickHouse's [`remote`](https://clickhouse.com/docs/sql-reference/table-functions/remote)
table function or a backup, point the Application's clients at the new host, then remove the old component.
