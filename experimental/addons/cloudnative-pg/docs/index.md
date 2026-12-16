---
title: CloudNativePG
---

The cloudnative-pg addon installs [CloudNativePG](https://cloudnative-pg.io), the operator that runs PostgreSQL on
Kubernetes: a primary and streaming replicas with automatic failover, connection pooling through PgBouncer, and,
with the Barman Cloud Plugin, continuous backups to object storage with point-in-time recovery. Apps write the
Postgres clusters and databases they need beside themselves, and the operator keeps them running.

The addon's definitions are the `v1alpha1` API line of the `cloudnative-pg` crate, so an Application names each one
in full, as `cloudnative-pg/v1alpha1/cluster`; the installed definition is `cloudnative-pg-v1alpha1-cluster`. The
object store for backups is in a crate of its own, `barman-cloud`, installed with backups. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each
has its own reference page, linked from the [addon's overview](/addons/catalog/cloudnative-pg/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable cloudnative-pg
```

This installs the `cloudnative-pg` chart `0.30.0` (CloudNativePG 1.31) from `https://cloudnative-pg.io/charts` into
`cnpg-system`, on every cluster, or the ones `clusters` names. Check it is running:

```shell
vela status addon-cloudnative-pg -n vela-system
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.33 or later, the oldest CloudNativePG 1.31 is tested on.
`chartInstall=false` installs the definitions alone, for a cluster that already runs CloudNativePG 1.31 or later
some other way.

`version` takes a chart version, or a range such as `~0.30.0`, from `0.30.0`. CloudNativePG asks that an upgrade
moves one minor at a time, and every operator upgrade restarts the Postgres instances, replicas first, so an upgrade
that skips a minor is refused, as is going back to an older version.

### CRDs

The chart carries CloudNativePG's CRDs among its templates, so every installer upgrades them with the operator.
Disabling the addon leaves them, on every installer, with every Postgres cluster in them: the operator going doesn't
take the databases with it.

### Postgres images

The addon installs a `ClusterImageCatalog` named `cloudnative-pg`, which every cluster component reads its Postgres
image from, by major: the newest minor of Postgres 15 to 19, pinned by digest, from CloudNativePG's own images. A
release of the addon refreshes them, so an addon upgrade rolls each cluster onto the new minor. `postgresImages` picks
the `standard` images, with the common extensions, or the `minimal` ones. The catalog carries PgBouncer for the
poolers too. With `imageRegistry` set, every image, the operator's among them, comes from that registry instead,
with `imagePullSecrets` to sign in to it.

A cluster component's `image` uses an image of your own instead, such as one with an extension built in.

### Backups

Backups are off by default. `backups=true` installs the [Barman Cloud Plugin](https://github.com/cloudnative-pg/plugin-barman-cloud)
beside the operator, and the `barman-cloud` crate with the
[`object-store`](/addons/catalog/cloudnative-pg/definitions/barman-cloud-v1alpha1-object-store) component. The plugin
issues its certificates with cert-manager, so the addon enables the cert-manager addon 3.0.0 or later when it's
missing.

```shell
vela addon enable cloudnative-pg backups=true
```

The plugin is how CloudNativePG archives and backs up from 1.26 on: the operator's own Barman Cloud support is
deprecated, and goes in 1.32, so the addon doesn't offer it, nor the images that carry it.

### Installing with Flux or Argo CD

`installWith=flux` installs the charts as Flux HelmReleases, and needs the fluxcd addon 4.0.0 or later;
`installWith=argo` writes Argo CD Applications, and needs the argocd addon 1.0.0 or later. Both are in the
experimental registry, and the addon enables either dependency when it is missing; an older one already enabled is
refused. The addon waits until Flux or Argo CD has the operator running before it reports healthy.

```shell
vela addon enable cloudnative-pg installWith=flux
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/cloudnative-pg/parameters) page.
For a chart setting with no parameter, the hidden `values` parameter passes chart values as they are, keyed by chart
(`cloudnative-pg` or `plugin-barman-cloud`). They override what the parameters set. Nothing checks them, so use it at
your own risk.

`replicas` runs more than one operator, one leading; `highAvailability` adds a PodDisruptionBudget, and needs
`replicas` of 2 or more. The Postgres clusters run whether the operator is up or not: it only needs to be there for
failover and changes. `monitoring` has the chart make a PodMonitor for the operator, and needs the prometheus addon.
`instanceManagerInPlaceUpdates` updates the instance manager inside each Postgres pod on an operator upgrade, rather
than restarting the pod.

Already running CloudNativePG, from a `helm install`, your own Argo CD Application or a Flux HelmRelease?
[Already running cloudnative-pg?](/addons/catalog/cloudnative-pg/already-running) has what the addon does with it,
what it refuses, and how to hand it over.

## A database for an app

Most apps want a database of their own, not a cluster of their own. A platform team runs a cluster, and each app
writes a [`database`](/addons/catalog/cloudnative-pg/definitions/cloudnative-pg-v1alpha1-database) component in it:
CloudNativePG makes the database, and a role that owns it, and generates the role's password into a Secret the app
reads. No password is written anywhere.

The shared cluster, two instances with PgBouncer in front:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-db
  namespace: default
spec:
  components:
    - name: shop-db
      type: cloudnative-pg/v1alpha1/cluster
      properties:
        instances: 2
        storage:
          size: 20Gi
      traits:
        - type: cloudnative-pg/v1alpha1/pooler
```

An app and its database, connecting through the pooler:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: catalog
  namespace: default
spec:
  components:
    - name: catalog
      type: cloudnative-pg/v1alpha1/database
      properties:
        cluster: shop-db
    - name: catalog-api
      type: webservice
      dependsOn: [catalog]
      properties:
        image: postgres:18
        cmd: [sh, -c, 'while true; do psql -c "select now()"; sleep 30; done']
        env:
          - name: PGHOST
            value: shop-db-pooler-rw
          - name: PGDATABASE
            value: catalog
          - name: PGUSER
            valueFrom:
              secretKeyRef:
                name: catalog-owner-password
                key: username
          - name: PGPASSWORD
            valueFrom:
              secretKeyRef:
                name: catalog-owner-password
                key: password
```

The cluster's status gives the instances ready and the primary; the database's says once the database and its owner
are made, and names the Secret:

```shell
vela status shop-db
vela status catalog
```

The crate's definitions:

| Definition | Type | What it is |
| --- | --- | --- |
| [`cluster`](/addons/catalog/cloudnative-pg/definitions/cloudnative-pg-v1alpha1-cluster) | Component | A Postgres cluster: a primary and replicas, with failover, WAL archiving and recovery |
| [`database`](/addons/catalog/cloudnative-pg/definitions/cloudnative-pg-v1alpha1-database) | Component | A database in a cluster, owned by a role whose password the operator generates |
| [`pooler`](/addons/catalog/cloudnative-pg/definitions/cloudnative-pg-v1alpha1-pooler) | Trait | PgBouncer in front of the cluster |
| [`scheduled-backup`](/addons/catalog/cloudnative-pg/definitions/cloudnative-pg-v1alpha1-scheduled-backup) | Trait | Backs the cluster up on a schedule |
| [`backup`](/addons/catalog/cloudnative-pg/definitions/cloudnative-pg-v1alpha1-backup) | Workflow step | Backs a cluster up now, and waits for it |
| [`connection`](/addons/catalog/cloudnative-pg/definitions/cloudnative-pg-v1alpha1-connection) | Source | How to reach a cluster another Application runs |
| [`object-store`](/addons/catalog/cloudnative-pg/definitions/barman-cloud-v1alpha1-object-store) | Component | Where clusters archive and back up to, in the `barman-cloud` crate, with `backups=true` |

## Credentials

No definition takes a credential's value. The passwords for a cluster's app role and a database's owner are
generated by the operator into Secrets, and those of a cluster's sign-in `roles` by a Job, which apps read by name. An object store's keys are read from a Secret in
the Application's namespace, which the component names, or from the pod's own cloud identity. That keeps them out of
the Application, and out of what KubeVela records about the objects it applies.

## Monitoring

With the prometheus addon installed, `monitoring: true` on a cluster component, or on its pooler, makes a PodMonitor
for it, which Prometheus picks up. The addon's own `monitoring` does the same for the operator.

## Multiple clusters

The operator, and the image catalog, install on every cluster the addon runs on, so a cluster component deploys to
whichever cluster its Application's topology names. A `database` must be in the same namespace, and on the same
Kubernetes cluster, as the Postgres cluster it goes in. The `connection` source reads the hub, so it finds a Postgres
cluster running there.

## Disabling

```shell
vela addon disable cloudnative-pg
```

It's refused while Applications use the addon's definitions; `--force` disables it anyway.
Disabling uninstalls the operator, and the plugin with backups on. The Postgres clusters keep running, and serving,
with no one to fail them over or change them until the operator is back. It leaves, on every installer:

- CloudNativePG's CRDs, and every cluster, database, pooler and backup in them, with their volumes and backups. To
  remove them, once nothing uses them, delete the Applications that made them first, then:

  ```shell
  kubectl get crd -o name | grep -E 'postgresql.cnpg.io|barmancloud.cnpg.io' | xargs kubectl delete
  ```

- The image catalog, which the clusters read their image from:

  ```shell
  kubectl delete clusterimagecatalog cloudnative-pg
  ```

- The namespace. Once nothing else of yours is in it, on each cluster the addon ran on:

  ```shell
  kubectl delete namespace cnpg-system
  ```
