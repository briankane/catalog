---
title: MongoDB
---

The MongoDB addon installs [MongoDB Controllers for Kubernetes](https://github.com/mongodb/mongodb-kubernetes), MongoDB's
own operator, and gives Applications a component for a MongoDB replica set of their own. The
[clickstack addon](/addons/catalog/clickstack) keeps HyperDX's own data on it too.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable mongodb
```

This installs the operator's chart `1.17.0` from `oci://quay.io/mongodb/helm-charts/mongodb-kubernetes` into the `mongodb`
namespace. The operator watches every namespace, for `MongoDBCommunity` alone: the chart's other kinds need MongoDB
Enterprise and Ops Manager. Check it is running:

```shell
vela status addon-mongodb -n vela-system
```

The addon needs KubeVela 1.12 or later.

The chart installs its CRDs from its `crds/` folder, which Helm never upgrades. After an addon upgrade that moves to a
chart with changed CRDs, apply them from the chart yourself.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/mongodb/parameters) page. For a chart
setting with no parameter, the hidden `values` parameter passes the
[chart values](https://github.com/mongodb/mongodb-kubernetes/blob/master/helm_chart/values.yaml) as they are, and
overrides what the parameters set. Nothing checks them, so use it at your own risk.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a HelmRelease, and needs the fluxcd addon 4.0.0 or later. `installWith=argo`
installs it as an Argo CD Application, and needs the argocd addon 1.0.0 or later. See
[Already running](./already-running.md) for taking over an operator installed another way.

### With the operator already installed

Where MongoDB's operator already runs on the cluster, installed some other way, enable the addon with
`chartInstall=false`. It installs the `replica-set` component alone and leaves the operator where it is:

```shell
vela addon enable mongodb chartInstall=false
```

The component needs an operator that serves `MongoDBCommunity` (`mongodbcommunity.mongodb.com/v1`) and watches the
Application's namespace. Out of the box, MongoDB's chart watches its own namespace only: a replica set anywhere else
waits with no status until the operator is told to watch it (`operator.watchNamespace`). The component brings its own
ServiceAccount for the database's pods, so nothing else needs setting up in the Application's namespace.

## An Application's own MongoDB

The `mongodb/v1alpha1/replica-set` component makes a MongoDB replica set in the Application's namespace, with the users
you list. Each user's password comes from a Secret in the same namespace, which you make first:

```shell
kubectl -n shop create secret generic orders-app --from-literal=password='...'
```

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders
  namespace: shop
spec:
  components:
    - name: orders
      type: mongodb/v1alpha1/replica-set
      properties:
        users:
          app:
            database: orders
            passwordSecret:
              name: orders-app
        storage:
          size: 50Gi
```

That is one member on MongoDB `8.0.40`, asking for 500m of CPU and 1 GiB of memory. `members` (1, 3, 5 or 7), `version`,
`cpu`, `memory` and `storage.class` change that. Each user signs in on the `admin` database and owns the database it
names, unless `roles` lists others. Every parameter is on the [Parameters](/addons/catalog/mongodb/parameters) page.

The replica set runs as a ServiceAccount of its own, `<name>-mongodb`, with a Role that lets it read its Secrets and
manage its own pods; the component makes both.

The component is healthy once the operator reports the replica set `Running`. Its details give its address, and the
Secrets the operator writes each user's connection strings into, `<name>-admin-<user>`:

```shell
vela status orders -n shop --detail
```

| Detail | Example |
| --- | --- |
| `uri` | `mongodb://orders-0.orders-svc.shop.svc.cluster.local:27017/?replicaSet=orders` |
| `version` | `8.0.40` |
| `connectionSecrets` | `orders-admin-app` |

An app reads its connection string from that Secret's `connectionString.standard` key.

## From another Application

The `mongodb/v1alpha1/connection` source reads a replica set another Application made, so a team's components take its
hosts from it rather than having them typed in:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders-api
  namespace: shop
  annotations: {app.oam.dev/cel-expressions: "true"}
spec:
  sources:
    - name: orders
      type: mongodb/v1alpha1/connection
      properties:
        name: orders
  components:
    - name: orders-api
      type: webservice
      properties:
        image: ghcr.io/example/orders-api:1.0.0
        env:
          - name: MONGODB_HOSTS
            value: '$(source.orders.hosts.join(","))'
          - name: MONGODB_SECRET
            value: '$(source.orders.secrets.app)'
```

It gives the replica set's `service`, its members' `hosts`, its `version`, `ready` (once it is `Running`), and `secrets`,
the name of each user's connection Secret. It reads no passwords or connection strings: an app reads those from the
Secret, which must be in its own namespace to mount, so a team on another namespace's replica set has its user's Secret
copied over by the platform. It caches for five minutes and keeps serving the last good read if the replica set can't
be read. Under KubeVela's authentication, it reads as the Application's user, who needs `get` on
`mongodbcommunity.mongodbcommunity.mongodb.com` in the replica set's namespace.

## Disabling

`vela addon disable mongodb` uninstalls the operator, and is refused while an Application still uses
`mongodb/v1alpha1/replica-set`, or the clickstack addon is enabled. The CRDs stay, and so does every replica set in them,
with its volumes; with no operator they are left as they are until it comes back.
