---
title: Vitess
---

The vitess addon installs [vitess-operator](https://github.com/planetscale/vitess-operator), which runs
[Vitess](https://vitess.io/) on Kubernetes: sharded, MySQL-compatible databases, with online schema changes,
resharding and backups. Applications talk to a Vitess cluster through vtgate as they would to MySQL, while Vitess
spreads each keyspace's rows across shards, each shard a primary MySQL with its replicas.

The addon's definitions are the `v1alpha1` API line of the `vitess` crate, so an Application names each one in full,
as `vitess/v1alpha1/cluster`; the installed definition is `vitess-v1alpha1-cluster`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each
has its own reference page, linked from the [addon's overview](/addons/catalog/vitess/).

| Definition | Type | What it makes |
| --- | --- | --- |
| `vitess/v1alpha1/cluster` | Component | A Vitess cluster: keyspaces behind vtgate, a stable MySQL Service, NetworkPolicies, backups |
| `vitess/v1alpha1/keyspace` | Trait | A keyspace of a cluster, set by a team of its own |
| `vitess/v1alpha1/schema` | Workflow step | DDL as online schema changes, and a keyspace's VSchema |
| `vitess/v1alpha1/vreplication` | Workflow step | One phase of a MoveTables or Reshard workflow |
| `vitess/v1alpha1/backup` | Workflow step | A backup now, of a keyspace or the whole cluster |
| `vitess/v1alpha1/connection` | Source | How to reach a cluster: host, port, keyspaces, users Secret, readiness |

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable vitess
```

This installs vitess-operator `2.17.2`, which runs Vitess 24 and 23, in `vitess-system`, and makes the `vitess`
namespace for clusters to run in. vitess-operator has no Helm chart: its release ships plain manifests, which the
addon applies as they ship, with a hardened Deployment, and its CRDs from a Job. Check it is running:

```shell
vela status addon-vitess -n vela-system
```

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `version` is `2.17.2` (Vitess 24 and 23) or
`2.16.0` (Vitess 23 and 22): the operator is part of the addon, so a newer one comes with a newer addon version.

### amd64 nodes

Vitess publishes its images, and vitess-operator's, for amd64 only. On a cluster with arm64 nodes, place the operator
on amd64 ones with `nodeSelector`, and each cluster's pods with its `affinity`:

```shell
vela addon enable vitess nodeSelector.kubernetes\.io/arch=amd64
```

An image pull that fails on an arm64 node reports `no match for platform in manifest`, which the addon's check names.

### Namespaces

The operator runs clusters only in the namespaces `namespaces` lists, `vitess` by default, through a RoleBinding of
its ClusterRole in each: it never holds cluster-wide rights over Secrets, Pods and volume claims. The addon makes
`vitess`; any other namespace is yours to make first, and the addon refuses one that doesn't exist. The operator
watches its own namespace, `vitess-system`, as well: its backup controller finds its own Pod there to start the
subcontroller that lists each cluster's backups as VitessBackup objects. Clusters don't run there, and the addon
refuses `vitess-system` in `namespaces`.

```shell
vela addon enable vitess namespaces='{payments,orders}'
```

`namespaces='{"*"}'` lets the operator run clusters anywhere, bound cluster-wide. That loses the in-use guard (see
[Disabling](#disabling)), as an admission policy can only look for clusters one namespace at a time; deletion
protection still holds.

### Clusters

The addon installs the operator on the hub by default; `clusters` names the clusters to install it on in its place:

```shell
vela addon enable vitess clusters='{db-eu,db-us}'
```

The definitions install on the hub, where Applications are written. An Application's Vitess clusters still need a
topology policy that sends them to a cluster with the operator.

### CRDs

vitess-operator's eight CRDs come from its release, not from the addon. A Job on each cluster downloads them from
GitHub and applies them, server-side, before the operator starts, and again on each upgrade. A cluster that can't
reach GitHub needs `crdsURL` set to a mirror holding the same `v2.17.2/deploy/crds/` layout, and `imageRegistry` to a
registry mirroring `planetscale/vitess-operator`.

### The checks

Jobs run on each cluster on every install, upgrade and parameter change, from the `ghcr.io/kubevela/addon-migrate`
image (`migration.image` names a mirror's copy). They read, and never write.

- Before anything is applied, a check refuses a cluster that already runs a vitess-operator the addon didn't install,
  found by name or by image in any namespace, or holds the cluster-wide objects upstream's manifests make
  (`ClusterRole` and `ClusterRoleBinding` `vitess-operator`, the `vitess` PriorityClasses). Two operators would fight
  over the same clusters. Nothing is changed. See [Already running vitess-operator?](#already-running-vitess-operator).
- Before anything is applied, a check refuses a namespace in `namespaces` that doesn't exist.
- After the deploy, a check waits until the CRDs are established and the operator is ready and holds its leader lock.

A check that refuses keeps retrying, so the addon waits, unhealthy, until what it found is put right.
`vela status addon-vitess -n vela-system` names the check that's waiting, such as `guard-1a2b3c4d5e is not healthy`,
and its Job's log says why:

```shell
kubectl -n vela-system logs job/addon-vitess-guard-1a2b3c4d5e
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/vitess/parameters) page. Some to
know:

- `installOperator=false` installs the definitions and deletion protection alone, for a cluster with a
  vitess-operator of its own.
- `replicas` runs the operator that many times, one leading.
- `monitoring=true` adds a PodMonitor on the operator's metrics for the prometheus addon's Prometheus.
- `nodeSelector`, `tolerations`, `affinity` and `priorityClassName` place the operator.

## A cluster

vtgate signs MySQL clients in with the users in a `users.json` file, in a Secret you make. Each user has a password,
or the hash MySQL's `mysql_native_password` keeps:

```json
{
  "shop": [{"Password": "<a password of your own>", "UserData": "shop"}],
  "reports": [{"MysqlNativePassword": "*9E128DA0C64A6FCCCDCFBDD0FC0A2C967C6DB36F", "UserData": "reports"}]
}
```

```shell
kubectl -n vitess create secret generic orders-users --from-file=users.json
```

Then a cluster, with one unsharded keyspace:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders
  namespace: vitess
spec:
  components:
    - name: orders
      type: vitess/v1alpha1/cluster
      properties:
        version: "24"
        users:
          secret: orders-users
        keyspaces:
          - name: commerce
```

The operator brings up three etcd pods, vtctld, vtgate and two tablets, a primary and a replica, which takes a few
minutes. vtgate is then `orders.vitess.svc:3306`:

```shell
kubectl -n vitess run mysql --rm -it --image=mysql:8.4 -- mysql -h orders -u shop -p commerce
```

The addon never sees the password: the definition names the Secret, and vtgate reads it, again every 30 seconds, so
a changed password takes effect without a restart. `allowPasswordless: true` leaves the Secret out and lets anyone
who reaches vtgate in, for a test cluster only; the component's status warns while it's on.

`version` is required, with no default, so an addon upgrade never moves a cluster's major. `mysql` is `8.4` by
default; see [MySQL 8.0 to 8.4](#mysql-80-to-84) for older clusters.

### Isolation

vtctld, the tablets, mysqld, vtorc and the cluster's etcd take no credentials: anyone who can reach them can read and
change every row. So the component renders NetworkPolicies, on by default, that let only the cluster's own pods, the
crate's steps and the operator reach them, and open only vtgate's MySQL port to the cluster's namespace.
`isolation.clients` opens it to other namespaces or pods:

```yaml
        isolation:
          clients:
            - namespaces:
                kubernetes.io/metadata.name: shop
```

The policies need a CNI that enforces them, such as Calico or Cilium; without one, they're accepted and ignored.

### TLS

`tls.issuer` has cert-manager make vtgate's certificate for the component's Service names, and `tls.secret` names a
`kubernetes.io/tls` Secret of your own. `requireTLS` refuses clients that don't use it.

### Keyspaces and resharding

Each keyspace is a database with its own shards: `shards: 1` is an unsharded keyspace, the default. A keyspace's
shards hold its data on their volumes, so its shard count never changes in place: the addon's admission policy refuses
it. To reshard:

1. Set `reshardTo` to the new count. The operator brings the new shards up beside the old ones, empty.
2. Run the `vitess/v1alpha1/vreplication` step with `type: reshard`, `action: create`, then `switch-traffic`, then
   `complete`. The data is copied, kept in step, and traffic moved over.
3. Set `shards` to the new count and take `reshardTo` out. The old shards go.

A keyspace taken out of `keyspaces` stays until its tablets have been scaled to 0, which the component's status says.

### Schema changes

The `vitess/v1alpha1/schema` step applies DDL as online schema changes, which take no lock on the table, and waits for
each to finish. A workflow that changes the schema after each deploy:

```yaml
  workflow:
    steps:
      - name: deploy
        type: deploy
      - name: schema
        type: vitess/v1alpha1/schema
        properties:
          cluster: orders
          keyspace: commerce
          sql: ALTER TABLE product ADD COLUMN IF NOT EXISTS weight INT
```

### Backups

`backup` sets where a cluster's backups go: an S3 bucket, on AWS or any S3-compatible store such as SeaweedFS or
Ceph's, by a Secret holding an AWS credentials file, or a ReadWriteMany volume claim. New tablets restore from the
latest backup, so a cluster that scales or replaces a tablet needs one.

```yaml
        backup:
          location:
            s3:
              bucket: vitess-backups
              region: eu-west-1
              credentials:
                secret: orders-s3
          schedules:
            - name: nightly
              schedule: "0 2 * * *"
```

The `vitess/v1alpha1/backup` step takes one now. The operator lists each backup in the location as a VitessBackup
in the cluster's namespace:

```shell
kubectl get vitessbackups -n vitess
```

The backups stay when the cluster goes: they're in the bucket or the volume, not in Kubernetes, and a cluster made
again with the same name and location restores from the latest. Schedules need Vitess 24 and operator 2.17.

### An external lockserver

Each cluster runs three etcd pods of its own for its topology by default. `externalLockserver` points it at one you
run, shared by several clusters, each under a root path of its own, with its client certificate from a Secret:

```yaml
        externalLockserver:
          address: etcd.platform.svc:2379
          rootPath: /vitess/orders
          tls:
            secret: orders-etcd-client
```

A lockserver with no certificate is refused unless `allowInsecure` says the network is one you trust.

## Upgrades

### Vitess

A cluster moves one major at a time: set `version` to the next major, which the addon's operator must run. The
addon's policy refuses a skip, a downgrade, and a major the operator doesn't run. To go from 23 to 25, then:

1. Upgrade the addon to the version whose operator runs 24 and 23, and set each cluster to 24.
2. Upgrade the addon to the one running 25 and 24, and set each cluster to 25.

The operator rolls the tablets one at a time per shard, with a planned failover off each primary first. With
`updateStrategy: External` it waits until something sets the `rollout.planetscale.com/released` annotation.

### MySQL 8.0 to 8.4

MySQL reads 8.0's data in 8.4 only after a clean shutdown, and never back. So the move is two applies:

1. Set `prepareMySQL84: true`, with `mysql` still `8.0`, and apply that on its own. Every tablet restarts with
   `innodb_fast_shutdown=0`. Wait until the component is healthy again.
2. Set `mysql: "8.4"` and take `prepareMySQL84` out.

The addon's policy refuses the second before the first, and any move from 8.4 back to 8.0.

### The operator

`vela addon upgrade vitess` moves the operator and its CRDs, with the checks before and after. The operator restarts;
the clusters keep running through it.

## Deletion protection

Deleting a `VitessCluster` deletes every tablet's volume, and the data on it. So the addon's admission policy refuses
deleting one labelled `vitess.oam.dev/deletion-protection=true`, which the component sets while
`deletionProtection` is on, the default. That holds for `kubectl delete`, for `vela delete`, and for an Application
that drops the component. To delete a cluster:

1. Set `deletionProtection: false` and apply that on its own.
2. Delete it, or the Application.

If the Application was deleted first, it waits on the refusal, and KubeVela refuses any change to an Application
being deleted. Label the cluster itself instead, and the delete finishes on KubeVela's next retry, within a few minutes:

```shell
kubectl -n <namespace> label vitesscluster <name> vitess.oam.dev/deletion-protection=false --overwrite
```

## Disabling

`vela addon disable vitess` is refused while any Vitess cluster or lockserver exists in the namespaces the operator
runs clusters in: the operator is what would delete their pods and volumes cleanly. Delete the clusters first, then
disable again. The `vitess` namespace stays, with any Secrets in it, as do the CRDs.

## Already running vitess-operator?

The addon refuses a cluster where a vitess-operator it didn't install runs, from upstream's `operator.yaml` say, as
two operators would fight over every cluster. Either:

- Use the definitions with the operator you have: `vela addon enable vitess installOperator=false`. The crate's
  clusters still get deletion protection; the rest of the policies and the checks need the addon's own operator.
- Or remove the operator first, then enable the addon, whose operator takes the clusters over. Never
  `kubectl delete -f operator.yaml`: Vitess's examples bundle the CRDs in it, and deleting a CRD deletes every cluster
  of its kind with their volumes. Delete the operator's own objects by name, leaving the CRDs and the clusters:

  ```shell
  kubectl -n <its namespace> delete deployment/vitess-operator serviceaccount/vitess-operator
  kubectl delete clusterrolebinding/vitess-operator clusterrole/vitess-operator
  kubectl delete priorityclass/vitess priorityclass/vitess-operator-control-plane
  ```
