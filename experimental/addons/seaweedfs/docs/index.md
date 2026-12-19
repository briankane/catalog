---
title: SeaweedFS
---

The SeaweedFS addon installs the [SeaweedFS operator](https://github.com/seaweedfs/seaweedfs-operator) and gives
Applications S3-compatible storage of their own: a store, buckets on it, and keys to them. A store can also be shared,
so one platform store holds many teams' buckets.

| Component or step | Makes |
| --- | --- |
| `seaweedfs/v1alpha1/cluster` | A store: masters, volume servers, a filer and an S3 gateway |
| `seaweedfs/v1alpha1/bucket` | A bucket, with a key of its own in a Secret |
| `seaweedfs/v1alpha1/s3-user` | A user and its key, for a key that reaches several buckets |
| `seaweedfs/v1alpha1/s3-policy`, `s3-role`, `s3-oidc-provider` | IAM policies, and roles assumed with a workload's own identity token |
| `seaweedfs/v1alpha1/bucket-lifecycle`, `bucket-notifications` | Traits for a bucket's expiry rules and its event notifications |
| `seaweedfs/v1alpha1/csi-driver` | A CSI driver and StorageClass mounting a store as volumes |
| `seaweedfs/v1alpha1/admin-script` | `weed shell` commands on a schedule, such as rebalancing |
| `seaweedfs/v1alpha1/backup`, `restore` | Workflow steps that snapshot a store's metadata and restore it |
| `seaweedfs/v1alpha1/connection` | A source giving a store's endpoints to another Application |

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable seaweedfs
```

This installs the operator's chart `0.2.2` from `https://seaweedfs.github.io/seaweedfs-operator/helm` into the
`seaweedfs` namespace, with its CRDs. The operator watches every namespace. Check it is running:

```shell
vela status addon-seaweedfs -n vela-system
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.30 or later.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/seaweedfs/parameters) page. For a
chart setting with no parameter, the hidden `values` parameter passes the
[chart values](https://github.com/seaweedfs/seaweedfs-operator/blob/1.0.49/deploy/helm/values.yaml) as they are, and
overrides what the parameters set. Nothing checks them, so use it at your own risk.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a HelmRelease, and needs the fluxcd addon 4.0.0 or later. `installWith=argo`
installs it as an Argo CD Application, and needs the argocd addon 1.0.0 or later. See
[Already running](./already-running.md) for taking over an operator installed another way.

### With the operator already installed

Where the SeaweedFS operator already runs on the cluster, installed some other way, enable the addon with
`chartInstall=false`. It installs the definitions alone and leaves the operator where it is:

```shell
vela addon enable seaweedfs chartInstall=false
```

The definitions need an operator from chart 0.2.2 (operator 1.0.49) or later that watches the Application's namespace.
Out of the box the chart watches its own namespace only; the addon sets `rbac.clusterWide`.

## An Application's own store

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: media
  namespace: shop
spec:
  components:
    - name: files
      type: seaweedfs/v1alpha1/cluster
      properties:
        volume:
          storage: 50Gi
    - name: uploads
      type: seaweedfs/v1alpha1/bucket
      properties:
        cluster:
          name: files
```

`files` is a store on SeaweedFS `4.57`: one master, one volume server with a 50 GiB volume, one filer with a 1 GiB
volume for its metadata, and one S3 gateway. Its S3 endpoint is `http://files-s3.shop:8333`. Three or five masters
keep a quorum through the loss of one or two; more volume servers spread the data.

`uploads` is a bucket on it, with a key of its own. The operator makes the key and writes it into the Secret
`uploads-s3`, under `accessKey` and `secretKey`; no definition ever holds it. An app reads it from there:

```yaml
env:
  - name: AWS_ACCESS_KEY_ID
    valueFrom: {secretKeyRef: {name: uploads-s3, key: accessKey}}
  - name: AWS_SECRET_ACCESS_KEY
    valueFrom: {secretKeyRef: {name: uploads-s3, key: secretKey}}
  - name: AWS_ENDPOINT_URL_S3
    value: http://files-s3.shop:8333
```

Each component is healthy once the operator reports it Ready. `vela status media -n shop --detail` gives the store's
endpoints, and the bucket's name, endpoint, user and Secret.

The key's user is the bucket's owner, with read, write, list and tagging on it (`key.actions`). Its name is
`<namespace>-<component>`, `shop-uploads` here, since user names are global to a store. `key: false` makes the bucket
with no key, for buckets reached through an `s3-user`'s key or a role.

## A shared store

A platform team can run one store and share it with the namespaces that keep buckets on it:

```yaml
    - name: shared
      type: seaweedfs/v1alpha1/cluster
      properties:
        master:
          replicas: 3
        volume:
          replicas: 3
          storage: 500Gi
        shareWith: [team-a, team-b]
```

`shareWith` makes a `ResourceReferenceGrant` beside the store, which lets those namespaces' buckets, users, policies,
roles and CSI drivers use it. A team's bucket then names the store's namespace:

```yaml
    - name: reports
      type: seaweedfs/v1alpha1/bucket
      properties:
        cluster:
          name: shared
          namespace: storage
```

Anything pointing at a store it isn't shared with waits, reporting `ClusterRefForbidden`. Bucket names are global to a
store too: on a shared store, a second `reports` from another team reports `BucketAlreadyExists`, so name buckets with
`name` where teams may clash.

A bucket is kept when its component goes (`reclaimPolicy: Retain`), with its data. Making it again from a new component
needs `adoptExisting: true`; it's off by default, so no component takes over a bucket another made.

### Reading a shared store's address

The `seaweedfs/v1alpha1/connection` source reads a store another Application made, so a team's components take its
endpoints from it rather than having them typed in:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: reports
  namespace: team-a
  annotations: {app.oam.dev/cel-expressions: "true"}
spec:
  sources:
    - name: store
      type: seaweedfs/v1alpha1/connection
      properties:
        name: shared
        namespace: storage
  components:
    - name: reports
      type: seaweedfs/v1alpha1/bucket
      properties:
        cluster:
          name: shared
          namespace: storage
    - name: reporter
      type: webservice
      properties:
        image: ghcr.io/example/reporter:1.0.0
        env:
          - name: AWS_ENDPOINT_URL_S3
            value: '$(source.store.s3)'
```

It gives the store's `s3` and `filer` endpoints, its `version`, and `ready`. It reads no keys: the bucket's key stays in
its Secret, read as above. It caches for five minutes and keeps serving the last good read if the store can't be read.
Under KubeVela's authentication, it reads as the Application's user, who needs `get` on `seaweeds.seaweed.seaweedfs.com`
in the store's namespace.

## Volumes from a store

The `csi-driver` component mounts a store as volumes through a StorageClass. It needs the operator's CSI controller,
which is off by default: enable the addon with `csi=true`. That also grants the operator cluster-wide rights to manage
the CSI driver's RBAC, including `bind` and `escalate` on roles, so turn it on only where you'll use it. The addon also grants
the operator `deletecollection` on ClusterRoles and their bindings, which the chart leaves out and the operator needs to
clean up a deleted CSI driver; without it the driver never goes.

## Backups

A store's backup destinations, and any schedules, go in the `cluster` component's `backup`. A destination's credentials
are read from a Secret in the store's namespace, named in `credentialsSecret`, under the keys SeaweedFS reads
(`AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` for S3). The `backup` and `restore` workflow steps take a snapshot, or
load one, on demand:

```yaml
  workflow:
    steps:
      - name: snapshot
        type: seaweedfs/v1alpha1/backup
        properties:
          cluster: files
          storage: offsite
```

A snapshot holds the filer's metadata: where each file's data is. A restore needs the volume servers' data still
there.

## Copying buckets in from another store

The `mirror` workflow step copies buckets from any S3-compatible store into a bucket component's bucket, or between
any two S3 stores, with rclone in a Job, then checks the copy. Each store's key is a Secret named in the step, never
a value written into it. [Moving off MinIO](/addons/catalog/seaweedfs/moving-from-minio) walks through a whole move
with it; the [step's page](/addons/catalog/seaweedfs/definitions/seaweedfs-v1alpha1-mirror) has the fields.

## Disabling

`vela addon disable seaweedfs` uninstalls the operator, and is refused while an Application still uses one of its
definitions. The CRDs stay, and so does every store in them with its volumes; with no operator they are left as they
are until it comes back.
