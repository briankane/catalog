---
title: MySQL
---

The mysql addon installs the [Percona Operator for MySQL](https://docs.percona.com/percona-operator-for-mysql/ps/),
which runs MySQL 8.4 on Kubernetes. A cluster is one primary and two standbys kept in step by MySQL's own group
replication, behind proxies that send writes to whichever member is the primary. When the primary is lost, a standby
takes over and the address stays the same. The server is
[Percona Server for MySQL](https://docs.percona.com/percona-server/8.4/), which MySQL clients and tools work against
unchanged.

**A restore brings back the last backup, not the last minute.** Percona calls the operator's point-in-time recovery a tech
preview, not for production, so the addon leaves it out. After a bad `DELETE` or a dropped table, everything written since
the last backup is lost: the [schedule](#backups) sets how much that can be.

| You need | Use |
| --- | --- |
| One application's MySQL: a primary, standbys, one address | this addon |
| More data or writes than one primary can take: sharding, online schema changes | the [vitess](/addons/catalog/vitess/) addon |

The addon's definitions are the `v1alpha1` API line of the `mysql` crate, so an Application names each one in full, as
`mysql/v1alpha1/cluster`; the installed definition is `mysql-v1alpha1-cluster`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/mysql/).

| Definition | Type | What it makes |
| --- | --- | --- |
| `mysql/v1alpha1/cluster` | Component | A MySQL cluster behind one Service, with users, databases and scheduled backups |
| `mysql/v1alpha1/backup` | Workflow step | A backup now, waiting until it's stored |
| `mysql/v1alpha1/restore` | Workflow step | The cluster put back to a backup, in place |
| `mysql/v1alpha1/connection` | Source | How to reach a cluster: host, ports, each user's Secret, readiness |

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable mysql
```

This installs the operator `1.3.0` from its Helm chart into `mysql-system`, and makes the `mysql` namespace for databases to
run in. Check it is running:

```shell
vela status addon-mysql -n vela-system
```

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. Percona tests operator 1.3 on Kubernetes 1.34 and
later. `version` is the operator's chart version, exact: the CRDs come from the same release, so a range is refused.
Percona supports moving up one operator minor at a time, so each comes with a later version of the addon.

`installWith` picks what installs the chart: `vela` (the default), `flux` (a HelmRelease, with the fluxcd addon 4.0.0 or
later) or `argo` (an Argo CD Application, with the argocd addon 1.0.0 or later).

### Namespaces

The operator runs databases only in the namespaces `namespaces` lists, `mysql` by default, through a Role and RoleBinding in
each. It reads its own namespace, `mysql-system`, as well. It holds no cluster-wide rights over Secrets, Pods and volume
claims. The addon makes `mysql`; any other namespace is yours to make first, and the addon refuses one that doesn't exist.

```shell
vela addon enable mysql namespaces='{mysql,payments}'
```

`namespaces='{"*"}'` lets the operator run databases anywhere, through a ClusterRole that can read every Secret in the
cluster. It also loses the in-use guard (see [Disabling](#disabling)), as an admission policy can only look for clusters one
namespace at a time. Deletion protection still holds.

### Clusters

The addon installs the operator on the hub by default; `clusters` names the clusters to install it on in its place:

```shell
vela addon enable mysql clusters='{db-eu,db-us}'
```

The definitions install on the hub, where Applications are written. An Application's databases still need a topology policy
that sends them to a cluster with the operator. The `connection` source, and the `backup` and `restore` steps, read the hub
alone.

### CRDs

The operator's four CRDs come from its release, not from the chart's `crds/` folder, which Helm never upgrades. A Job on
each cluster downloads them from GitHub and applies them, server-side, before the operator starts, and again on each
upgrade. A cluster that can't reach GitHub needs `crdsURL` set to a mirror holding the same `v1.3.0/deploy/crd.yaml` layout.
`imageRegistry` pulls the operator from a registry mirroring Docker Hub, and each cluster component takes its own.

### The checks

Jobs run on each cluster on every install, upgrade and parameter change, from the `ghcr.io/kubevela/addon-migrate` image
(`migration.image` names a mirror's copy). They read, and never write.

- Before anything is applied, a check refuses a cluster that already runs the Percona Operator for MySQL in a way the addon
  can't take over: one applied from Percona's `bundle.yaml`, say, or a Helm release under another name. Two operators would
  fight over the same databases. A plain `helm install` of release `mysql` in `mysql-system`, or the release `releaseName`
  names, is taken over in place. See [Already running mysql?](#already-running-mysql).
- Before anything is applied, a check refuses a namespace in `namespaces` that doesn't exist.
- After the deploy, a check waits until the CRDs are established and the operator is ready, and names what keeps it
  waiting, such as an image it can't pull.

A check that refuses keeps retrying, so the addon waits, unhealthy, until what it found is put right.
`vela status addon-mysql -n vela-system` names the check that's waiting, such as `guard-1a2b3c4d5e is not healthy`, and its
Job's log says why:

```shell
kubectl -n vela-system logs job/addon-mysql-guard-1a2b3c4d5e
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/mysql/parameters) page. Some to know:

- `chartInstall=false` installs the definitions and deletion protection alone, for a cluster with a Percona Operator of its
  own. Each cluster component then names that operator's namespace in `operatorNamespace`.
- `replicas` runs the operator that many times, one leading, and `highAvailability` keeps one up through node drains.
- `telemetry` is off. On, the operator reports its version and its databases' versions and sizes to Percona.

## A database for an application

Three MySQL members, a database and its user, and an app that signs in with the connection string from the user's Secret:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: mysql
spec:
  components:
    - name: shop-db
      type: mysql/v1alpha1/cluster
      properties:
        storage:
          size: 20Gi
        users:
          - name: shop
            databases:
              - shop
        backup:
          s3:
            bucket: shop-backups
            credentials:
              secret: shop-backup-s3
          schedule: "0 2 * * *"
    - name: api
      type: webservice
      dependsOn:
        - shop-db
      properties:
        image: ghcr.io/acme/shop:1.4.0
        env:
          - name: DATABASE_URL
            valueFrom:
              secretKeyRef:
                name: shop-db-shop
                key: uri
```

The three members each need a node of their own, and the two proxies too: on a smaller cluster, set `spread: none`. A first
start takes a few minutes, as the members join one at a time. `shop-db` is healthy once every member is ready and the user can sign in, so `api` starts
only then.

Clients connect to `shop-db-haproxy.mysql.svc`:

| Port | Goes to |
| --- | --- |
| `3306` | the primary, for writes and for reads that must see them |
| `3307` | a standby, for reads that can be a moment behind. With one instance there's no standby, and nothing answers here |

### Users and passwords

A Job in the database's namespace makes a Secret for each user, once, named for the cluster and the user: `shop-db-shop`. It
holds `username`, `password`, `host`, `port`, `database` and `uri`. The password never passes through the Application, its
revisions or KubeVela's records of what it applied. To choose the password yourself, make the Secret first, with a
`password` key, and name it in the user's `secret`.

To change a password, change it in the Secret: the operator updates MySQL within seconds. Change `uri` in the same edit, as nothing
else will.

The operator only ever adds. Taking a user off the list leaves it in MySQL, and taking a grant away leaves the grant, so
drop either one yourself, as root:

```shell
kubectl -n mysql exec -it shop-db-mysql-0 -c mysql -- sh -c 'mysql -uroot -p"$(cat /etc/mysql/mysql-users-secret/root)"'
```

### Tables without a primary key

Group replication can't write to a table that has no primary key. Worse, one such table, even an empty one, stops the
operator from bringing the cluster back after every member has stopped. So the component has MySQL add a hidden key, `my_row_id`, to a
table made without one, and refuse MyISAM and the other engines that can't replicate. Applications see neither until they ask for
the column, or for such an engine. Your own lines in `configuration` come after these, so you can turn them off: don't,
unless every table has a key.

A table with an `AUTO_INCREMENT` column that isn't its primary key is refused when it's made: make that column the key.

### Who can connect

`isolation`, on by default, lets in only pods of the Application's own namespace and of the namespaces in `shareWith`, and
only through the proxies. `isolation: false` lets in every pod in the cluster. The NetworkPolicies work only where the
cluster's network enforces them, as Calico and Cilium do.

Connections are encrypted with a certificate the operator signs itself. `tls.issuer` takes one from a cert-manager issuer in
its place. Either way, the CA certificate is under `ca.crt` in the Secret `shop-db-ssl`, and the certificate names the
proxies' Service, so a client can check it.

### One instance

`instances: 1` runs MySQL with no standby, for development or data you can lose. A lost pod is an outage of a minute or
more until it's back, a lost node one until the volume can be mounted elsewhere, and a change of configuration restarts the only member.

### Connecting from another Application

The `connection` source reads how to reach a cluster, so an app doesn't spell out its names:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: reports
  namespace: mysql
  annotations:
    app.oam.dev/cel-expressions: "true"
spec:
  sources:
    - name: db
      type: mysql/v1alpha1/connection
      properties:
        name: shop-db
  components:
    - name: reports
      type: webservice
      properties:
        image: ghcr.io/acme/reports:2.1.0
        env:
          - name: DB_HOST
            value: "$(source.db.host)"
          - name: DB_PORT
            value: "$(string(source.db.readPort))"
          - name: DB_PASSWORD
            valueFrom:
              secretKeyRef:
                name: "$(source.db.secret)"
                key: password
```

`secret` is the first user's Secret, or that of the one `user` names. An environment variable takes a string, so a port needs
`string()` around it.

Sources need KubeVela's `featureGates.enableCelExpressions`. A pod reads Secrets of its own namespace only, so an
Application elsewhere needs a copy of the user's Secret, and its namespace in `shareWith`.

## Backups

`backup.s3` names a bucket in any S3-compatible store, and a Secret in the database's namespace with its keys:

```shell
kubectl -n mysql create secret generic shop-backup-s3 \
  --from-literal=AWS_ACCESS_KEY_ID=<access key> --from-literal=AWS_SECRET_ACCESS_KEY=<secret key>
```

A bucket Secret from the seaweedfs addon keeps the same keys as `accessKey` and `secretKey`, so copy them across. Set `endpoint` for a store that isn't
AWS, such as `http://seaweedfs-s3.seaweedfs.svc:8333`.

`schedule` is a cron line in UTC, and `keep` how many scheduled backups to hold: an older one is deleted, and its data in the bucket with it.
Reads and writes carry on during a backup. List them with their state and where they're stored:

```shell
kubectl -n mysql get ps-backup
```

The `backup` step takes one more, before a migration, say. Nothing deletes its data from the bucket: not `keep`, and not
deleting its object or its Application. To clear the object away, delete the Application: KubeVela makes one deleted by
itself again, which takes another backup.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-backup-now
  namespace: mysql
spec:
  components: []
  workflow:
    steps:
      - name: backup
        type: mysql/v1alpha1/backup
        properties:
          cluster: shop-db
```

### Restoring

The `restore` step puts a cluster back to a backup, in place. **The database is down while it runs, and everything written
since the backup is lost**, so `confirm` must repeat the cluster's name. A small database takes a few minutes, and up to ten
more where a member is slow to stop.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-restore
  namespace: mysql
spec:
  components: []
  workflow:
    steps:
      - name: restore
        type: mysql/v1alpha1/restore
        properties:
          cluster: shop-db
          from: shop-db-1a2b3c4d5e
          confirm: shop-db
```

`from` is a backup's name from `kubectl get ps-backup`. Where no such object is left, as on a new Kubernetes cluster, it's
the backup's place in the bucket: `s3://shop-backups/shop-db-2026-12-22-02:00:00-full`.

Keep the restore in an Application of its own. In the workflow of the Application that deploys the database, it would run
again each time that Application changes.

A backup holds MySQL's own users and passwords, so a restore needs the operator's passwords from when it was taken, in the
Secret `shop-db-secrets`. They stay when the cluster is deleted, unless `deleteVolumes` is on. **Keep a copy of that
Secret outside the cluster, beside your backups**: without it, a backup can't be restored anywhere else.

To restore into a new Kubernetes cluster:

1. Create `shop-db-secrets` there from your copy, and the bucket's keys.
2. Deploy the same cluster component, under the same name.
3. Run the `restore` step with the backup's `s3://` place.

The step then has the operator make every user in the cluster's list again, with the password in its Secret, so applications
sign in as before, even where the password or the list has changed since the backup. That takes a few seconds more.

## Changing a cluster

- A change to `configuration`, `resources` or the images restarts the members one at a time, standbys first.
- Upgrading the addon restarts no database. Each takes the new release's images the next time its Application changes.
- `storage.size` can grow, where the StorageClass allows it, and never shrink.
- `instances` can go up and down between 3, 5 and 7.
- The operator sizes MySQL's buffer pool and `max_connections` from the memory it's given, so give it more memory
  before raising either by hand.
- One transaction over about 143 MB is refused by group replication's default limit. Load large data in batches.

[Failover and recovery](/addons/catalog/mysql/failover) says what happens when a member is lost, and what to do when they
all are.

## Deleting a cluster

The component sets `deletionProtection`, on by default, which has the addon's admission policy refuse deleting the
cluster. That holds for `kubectl delete`, for `vela delete`, and for an Application that drops the component. To delete one:

1. Set `deletionProtection: false` and apply that on its own.
2. Delete it, or the Application.

If the Application was deleted first, it waits on the refusal, and KubeVela refuses any change to an Application being
deleted. Label the cluster itself instead, and the delete finishes on KubeVela's next retry, within a few minutes:

```shell
kubectl -n mysql label ps shop-db mysql.oam.dev/deletion-protection=false --overwrite
```

The last member can take up to ten minutes to stop. The volumes and the Secrets stay. A cluster made again under the same name, in the same namespace, takes them up, data and
passwords both. `deleteVolumes: true` deletes the volumes and the operator's passwords with the cluster. Each user's own Secret still
stays, as do `shop-db-psuser-root`, whose root password is no use any more, and `shop-db-ssl`, with its Certificates where
cert-manager signed it.

A volume that stays `Terminating` is still named by a pod. A failed restore keeps its pods, for their logs, as does one made
by hand: delete its Application, or the `ps-restore` itself, and the volume goes.

## Disabling

`vela addon disable mysql` is refused while an Application uses the addon's definitions, and waits while any MySQL cluster
is left in the namespaces the operator runs them in: the operator is what shuts them down in order. Delete the clusters, and
the disable finishes. The `mysql` namespace stays, with the volumes and Secrets in it, and so do the CRDs.

If the operator goes some other way, the databases keep serving and still fail over. Nothing takes scheduled backups,
makes users or recovers a full outage until it's back.

## Already running mysql?

[Already running mysql?](/addons/catalog/mysql/already-running) says what the addon does with an operator that's already
installed. To move from the old `mysql-operator` addon, see
[Moving from mysql-operator](/addons/catalog/mysql/moving-from-mysql-operator).

## Licences

The addon ships definitions and a reference to a chart, no images. The operator is Apache-2.0, and Percona Server for MySQL
is GPLv2. Percona is a trademark of Percona LLC, which doesn't make or support this addon.
