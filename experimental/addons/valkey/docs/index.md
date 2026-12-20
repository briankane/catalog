---
title: Valkey
---

The valkey addon installs hyperspike's [valkey-operator](https://github.com/hyperspike/valkey-operator), which runs
[Valkey](https://valkey.io/) on Kubernetes. Valkey is the BSD-licensed fork of Redis, taken at Redis 7.2.4 when
Redis changed its licence: it speaks the same protocol, so Redis clients and tools work against it unchanged. The
operator runs a Valkey as one standalone server or as a sharded Valkey Cluster, with passwords it generates, ACL users,
TLS from cert-manager, metrics, and backups to any S3-compatible store.

The addon's definitions are the `v1alpha1` API line of the `valkey` crate, so an Application names each one in full,
as `valkey/v1alpha1/cluster`; the installed definition is `valkey-v1alpha1-cluster`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each
has its own reference page, linked from the [addon's overview](/addons/catalog/valkey/).

| Definition | Type | What it makes |
| --- | --- | --- |
| `valkey/v1alpha1/cluster` | Component | A Valkey, standalone or sharded: a Service on 6379, a password, a NetworkPolicy, volumes if persistent |
| `valkey/v1alpha1/user` | Component | An ACL user of a Valkey, with only the keys and commands it's granted |
| `valkey/v1alpha1/backup` | Workflow step | A backup now, to a bucket, waiting until it's stored |
| `valkey/v1alpha1/scheduled-backup` | Trait | Backups of a Valkey on a schedule |
| `valkey/v1alpha1/connection` | Source | How to reach a Valkey: host, port, mode, the password's Secret, TLS, readiness |

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable valkey
```

This installs valkey-operator `0.5.4` from its Helm chart into `valkey-system`, and makes the `valkey` namespace for
Valkeys to run in. Check it is running:

```shell
vela status addon-valkey -n vela-system
```

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `version` is the operator's chart version,
exact: the CRDs come from the same release, so a range is refused. Each 0.x minor of the operator can change its
CRDs, so a later minor comes with a later version of the addon, and an upgrade moves one minor at a time.

`installWith` picks what installs the chart: `vela` (the default), `flux` (a HelmRelease, with the fluxcd addon 4.0.0
or later) or `argo` (an Argo CD Application, with the argocd addon 1.0.0 or later).

### Namespaces

The operator runs Valkeys only in the namespaces `namespaces` lists, `valkey` by default, through a Role and
RoleBinding in each. It never holds cluster-wide rights over Secrets, Pods and volume claims. The addon makes
`valkey`; any other namespace is yours to make first, and the addon refuses one that doesn't exist.

```shell
vela addon enable valkey namespaces='{valkey,payments}'
```

Scoped this way, the operator gives up two things it would do cluster-wide, as both read cluster-scoped objects:

- It doesn't read nodes, so it spreads a cluster's replicas across nodes by Kubernetes' own scheduling, not by zone.
- It doesn't read StorageClasses, so it can't check that a class named in `storage.class` allows volume expansion
  before growing a volume.

`namespaces='{"*"}'` lets the operator run Valkeys anywhere, through a ClusterRole, which gives both back and lets
the operator read every Secret in the cluster. It also loses the in-use guard (see [Disabling](#disabling)), as an
admission policy can only look for Valkeys one namespace at a time.

### Clusters

The addon installs the operator on the hub by default; `clusters` names the clusters to install it on in its place:

```shell
vela addon enable valkey clusters='{cache-eu,cache-us}'
```

The definitions install on the hub, where Applications are written. An Application's Valkeys still need a topology
policy that sends them to a cluster with the operator.

### CRDs

The operator's six CRDs come from its release, not from the chart's `crds/` folder, which Helm never upgrades. A Job
on each cluster downloads them from GitHub and applies them, server-side, before the operator starts, and again on
each upgrade. A cluster that can't reach GitHub needs `crdsURL` set to a mirror holding the same
`v0.5.4/config/crd/bases/` layout, and `imageRegistry` to a registry mirroring `ghcr.io/hyperspike`. The operator is
told not to install CRDs itself, so the Job is their only owner.

### The checks

Jobs run on each cluster on every install, upgrade and parameter change, from the `ghcr.io/kubevela/addon-migrate`
image (`migration.image` names a mirror's copy). They read, and never write.

- Before anything is applied, a check refuses a cluster that already runs a valkey-operator the addon can't take
  over, found by its Deployment's name or its image in any namespace: one applied from the project's `install.yaml`,
  say, or a Helm release under another name. Two operators would fight over the same Valkeys. Nothing is changed. A
  plain `helm install` of release `valkey` in `valkey-system`, or the release `releaseName` names, is taken over in
  place. See [Already running valkey?](#already-running-valkey).
- Before anything is applied, a check refuses a namespace in `namespaces` that doesn't exist.
- After the deploy, a check waits until the CRDs are established and the operator is ready, and names what keeps it
  waiting, such as an image it can't pull.

A check that refuses keeps retrying, so the addon waits, unhealthy, until what it found is put right.
`vela status addon-valkey -n vela-system` names the check that's waiting, such as `guard-1a2b3c4d5e is not healthy`,
and its Job's log says why:

```shell
kubectl -n vela-system logs job/addon-valkey-guard-1a2b3c4d5e
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/valkey/parameters) page. Some to
know:

- `chartInstall=false` installs the definitions alone, for a cluster with a valkey-operator of its own.
- `replicas` runs the operator that many times, one leading.
- `monitoring=true` adds a ServiceMonitor and alerts for the operator itself, for the prometheus addon's Prometheus.
  Each Valkey turns on its own metrics.
- `nodeSelector`, `tolerations` and `resources` place and size the operator.

## A Valkey

A cache, with no volumes, a password the operator generates, and a memory limit with an eviction policy:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-cache
  namespace: valkey
spec:
  components:
    - name: cache
      type: valkey/v1alpha1/cluster
      properties:
        config: |
          maxmemory 256mb
          maxmemory-policy allkeys-lru
```

That's a standalone server, the default `mode`, on Valkey 9.2. Clients reach it at `cache.valkey.svc:6379`. Its
password is in the Secret `cache`, key `password`, which the operator makes and nobody writes down:

```shell
kubectl -n valkey get secret cache -o jsonpath='{.data.password}' | base64 -d
```

`version` is `9.2` or `8.1`. Move up a minor at a time, since an older Valkey can't load what a newer one saved.

### Passwords

The operator generates a password unless `auth` names a Secret of yours, in the Application's namespace, holding one:

```shell
kubectl -n valkey create secret generic sessions-password --from-literal=password="$(openssl rand -base64 24)"
```

The component names the Secret and its key, never the password, so the password stays out of the Application, its
revisions and KubeVela's records of what it applied.

A Valkey with no password at all lets anyone who reaches it read and write every key. The component refuses one
unless `allowAnonymous` says so, and its status then starts with a warning.

### Who can connect

`isolation`, on by default, has the operator put a NetworkPolicy in front of the Valkey, letting in its own
namespace's pods and the operator. `shareWith` lets more namespaces in, and `isolation: false` lets in every pod in
the cluster. The NetworkPolicy works only where the cluster's network enforces policies, as Calico and Cilium do.

### Cluster mode and persistence

A sharded Valkey Cluster, three primaries with a replica each, keeping every write on a 5Gi volume per node, with a
password from a Secret of yours, and reachable from the `shop` namespace too:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: sessions
  namespace: valkey
spec:
  components:
    - name: sessions
      type: valkey/v1alpha1/cluster
      properties:
        mode: cluster
        shards: 3
        replicas: 1
        persistence: aof
        keepVolumes: true
        storage:
          size: 5Gi
        auth:
          secret: sessions-password
        shareWith:
          - shop
```

A Valkey Cluster needs a client that speaks its protocol, following the keys between shards, as most Redis clients
can. Neither `mode` nor the move between a cache and persistence can change once the Valkey is made.

`persistence` is `none` (a cache, the default), `rdb` (snapshots), `aof` (every write logged) or `rdb+aof`. With
persistence on, `keepVolumes` must be chosen, so deleting the Valkey is never a surprise: `true` keeps its volumes,
and the data on them, for a Valkey of the same name to take up; `false` deletes them with it.

With persistence on, a cluster waits for someone to approve a failover that could lose acknowledged writes; a cache
fails over by itself. [Failover](/addons/catalog/valkey/failover) has the details and the line that approves one.

## Users

An application that needs less than everything gets a user of its own, through Valkey's ACLs. A reader of the
catalog keys alone, beside the cache it reads:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-cache
  namespace: valkey
spec:
  components:
    - name: cache
      type: valkey/v1alpha1/cluster
    - name: catalog-reader
      type: valkey/v1alpha1/user
      properties:
        cluster: cache
        keys:
          - "%R~catalog:*"
        commands:
          - "+@read"
          - "-@dangerous"
```

The operator generates the user's password into a Secret named for the component, `catalog-reader-valkey-user`, beside its
username, the host, the port and a connection URI; `password` names a Secret of yours instead. `keys` are key
patterns (`~` reads and writes, `%R~` reads only, `%W~` writes only), and `commands` allow and deny commands and
categories in order. By default a user reads and writes every key, without the admin and dangerous commands; granting
`+@all`, `+@admin` or `+@dangerous` needs `allowAdmin`.

## Backups

The operator backs a Valkey up as an RDB file per shard to a bucket in any S3-compatible store, such as the seaweedfs
addon's. The store's keys sit in a Secret of yours, in the Valkey's namespace, under `AWS_ACCESS_KEY_ID` and
`AWS_SECRET_ACCESS_KEY`:

```shell
kubectl -n valkey create secret generic backup-keys \
  --from-literal=AWS_ACCESS_KEY_ID=<access key> --from-literal=AWS_SECRET_ACCESS_KEY=<secret key>
```

A nightly backup, as a trait, and one now, as a step after the deploy, before an upgrade say:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: sessions
  namespace: valkey
spec:
  components:
    - name: sessions
      type: valkey/v1alpha1/cluster
      properties:
        persistence: rdb
        keepVolumes: true
      traits:
        - type: valkey/v1alpha1/scheduled-backup
          properties:
            schedule: "0 3 * * *"
            bucket: valkey-backups
            endpoint: seaweedfs-s3.seaweedfs:8333
            insecure: true
            credentials:
              secret: backup-keys
  workflow:
    steps:
      - name: deploy
        type: deploy
      - name: backup-now
        type: valkey/v1alpha1/backup
        properties:
          cluster: sessions
          bucket: valkey-backups
          endpoint: seaweedfs-s3.seaweedfs:8333
          insecure: true
          credentials:
            secret: backup-keys
```

The step waits until the backup is stored, then reports the ValkeyBackup's name, such as `sessions-1a2b3c4d5e`. The
trait keeps the latest seven as objects in the cluster (`keep`); older ones go from the cluster, while their files stay
in the bucket for its lifecycle rules to expire.

A backup runs as a Job in the Valkey's namespace, which connects as soon as it starts. Where the network policy
controller lets a new pod in only some seconds after it starts, as k3s's does, the isolation policy refuses the Job's
connection and the backup fails with `connection refused`. On such a cluster, a Valkey you back up needs `isolation`
off until the operator retries the connection.

A new Valkey loads a backup before it starts, through `restore`. It needs as many shards as the backup: one for a
standalone server.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: sessions-restored
  namespace: valkey
spec:
  components:
    - name: sessions-restored
      type: valkey/v1alpha1/cluster
      properties:
        persistence: rdb
        keepVolumes: true
        restore:
          backup: sessions-1a2b3c4d5e
```

## Reaching a Valkey from another Application

The connection source reads a Valkey another Application runs, and gives its `host`, `port`, `mode`, the name of the
`secret` holding its password, whether it serves `tls` and whether it's `ready`. It reads no password: the app takes
its own from the Secret. Reading a source needs the Application's `app.oam.dev/cel-expressions` annotation, and
sources read the hub, so the Valkey must run there.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
  annotations:
    app.oam.dev/cel-expressions: "true"
spec:
  sources:
    - name: cache
      type: valkey/v1alpha1/connection
      properties:
        name: sessions
        namespace: valkey
  components:
    - name: shop
      type: webservice
      properties:
        image: ghcr.io/example/shop:1.0.0
        env:
          - name: VALKEY_HOST
            value: '$(source.cache.host)'
          - name: VALKEY_MODE
            value: '$(source.cache.mode)'
          - name: VALKEY_PASSWORD
            valueFrom:
              secretKeyRef:
                name: sessions-password
                key: password
```

The `shop` namespace reaches `sessions` because the Valkey's `shareWith` lists it. A Secret can't be read from
another namespace, so the shop's copy of the password is a Secret of its own, here `sessions-password` in `shop`.

## TLS and metrics

`tls.issuer` has cert-manager sign each Valkey's certificate, from a ClusterIssuer by default or an Issuer in the
namespace, and needs the cert-manager addon. `monitoring: true` adds the exporter beside each node and a
ServiceMonitor for the prometheus addon's Prometheus; the isolation policy then lets in `monitoringNamespace`,
`monitoring` by default.

## Disabling

Disabling deletes the addon's in-use marker first, which an admission policy refuses while any Valkey or ValkeyUser
exists in the namespaces the operator works in, naming one, since only the operator finalizes them. Delete the
Valkey components first, then disable again. KubeVela 1.12 also refuses the disable while an Application uses one of
the addon's definitions.

The CRDs stay, as they do for every addon, and so does the `valkey` namespace, with the Secrets in it.

## Moving from redis-operator

The catalog's `redis-operator` addon runs Spotahome's operator, archived since 2023. [Moving from
redis-operator](/addons/catalog/valkey/moving-from-redis-operator) moves a RedisFailover's data into a Valkey with the clients switched
over, and then retires the old addon safely.

## Already running valkey?

See [Already running valkey?](/addons/catalog/valkey/already-running) for how the addon takes on a valkey-operator something else
installed.
