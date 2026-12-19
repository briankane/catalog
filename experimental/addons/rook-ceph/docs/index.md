---
title: Rook Ceph
---

The rook-ceph addon installs [Rook](https://rook.io/), the operator that runs [Ceph](https://ceph.io/) on Kubernetes,
and Ceph's CSI drivers. Ceph turns the disks on your nodes into one pool of storage, replicated across them, and serves
it three ways: block volumes for ReadWriteOnce claims, a shared filesystem for ReadWriteMany claims, and S3 object
storage. Snapshots of block and filesystem volumes come with it.

The addon installs the operator and the drivers only. The Ceph cluster itself, and what it serves, are Applications
you write with the addon's definitions, so a cluster's disks and data are never in the addon's hands. The definitions
are the `v1alpha1` API line of the `rook-ceph` crate, so an Application names each one in full, as
`rook-ceph/v1alpha1/cluster`; the installed definition is `rook-ceph-v1alpha1-cluster`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/rook-ceph/).

| Definition | Type | What it makes |
| --- | --- | --- |
| `rook-ceph/v1alpha1/cluster` | Component | A Ceph cluster: its monitors, managers and an OSD on each disk it's given |
| `rook-ceph/v1alpha1/block-pool` | Component | A replicated pool for block volumes, with a StorageClass and a VolumeSnapshotClass |
| `rook-ceph/v1alpha1/filesystem` | Component | A shared CephFS filesystem, with a StorageClass and a VolumeSnapshotClass |
| `rook-ceph/v1alpha1/object-store` | Component | An S3 object store, with a StorageClass for buckets |
| `rook-ceph/v1alpha1/bucket` | Component | An S3 bucket, claimed in the Application's namespace, its keys in a Secret there |
| `rook-ceph/v1alpha1/object-user` | Component | An S3 user of a store, its keys in a Secret in `rook-ceph` |

None of them ever makes the cluster's default StorageClass unless you say so.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable rook-ceph
```

This installs Rook `v1.21.5` from the [rook-ceph chart](https://rook.io/docs/rook/latest-release/Helm-Charts/operator-chart/),
then the `ceph-csi-drivers` chart `1.1.1` that Rook pairs with it, both in the `rook-ceph` namespace, on the hub. The
drivers are Ceph CSI `v3.18.1`, run by the Ceph CSI operator that the first chart installs. Check it's running:

```shell
vela status addon-rook-ceph -n vela-system
```

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `version` takes any Rook 1.21 release, exact or a
range such as `~v1.21.5`: the drivers chart is the one Rook tests with that minor, so Rook 1.22 comes with a new version
of the addon.

### Snapshots

With `snapshots` on, the default, the drivers take and restore VolumeSnapshots, and the block pool and filesystem
components each make a VolumeSnapshotClass. That needs the VolumeSnapshot APIs and one snapshot controller on the
cluster, so enabling rook-ceph enables the [snapshot-controller addon](/addons/catalog/snapshot-controller/) first.

Where the cluster already runs a snapshot controller (RKE2, OpenShift, a cloud's add-on), keep it and tell the addon:

```shell
vela addon enable rook-ceph snapshotController=existing
```

`snapshots=false` leaves snapshots out altogether.

### Nodes

Rook runs its daemons privileged, so the addon labels `rook-ceph` for the `privileged` Pod Security level.

Each node that mounts Ceph volumes runs the drivers' node plugins, and how they mount depends on its kernel:

| Volume | Through the kernel (the default) | In user space |
| --- | --- | --- |
| Block (`rbd`) | the `rbd` module | `rbd-nbd`, through the `nbd` module: `storageClass.mounter: rbd-nbd` on the block pool |
| Filesystem (`cephfs`) | the `ceph` module | `ceph-fuse`, through FUSE: `storageClass.mounter: fuse` on the filesystem |

Most distributions ship both modules. The `rbd` node plugin won't start on a node where `modprobe rbd` fails, even for
`rbd-nbd` volumes, so turn the driver off with `drivers.rbd=false` where nodes have no `rbd` module. User-space mounts
stop working while the node plugin restarts, an upgrade included, so prefer the kernel where you can.

`nodePluginTolerations` lets the node plugins onto tainted nodes; without them a pod there can't mount a Ceph volume.

### Clusters

The addon installs Rook on the hub by default. `clusters` names the clusters to install it on in its place:

```shell
vela addon enable rook-ceph clusters='{storage-eu,storage-us}'
```

The definitions install on the hub, where Applications are written; an Application's Ceph cluster goes where its
topology policy sends it.

### CRDs

Rook's CRDs, and the Ceph CSI operator's, come from the charts and stay when the addon is disabled, with every Ceph
cluster, pool and bucket recorded in them. Delete them by hand only once nothing on the cluster uses Ceph:

```shell
kubectl get crd -o name | grep -E '\.ceph\.rook\.io$|\.csi\.ceph\.io$|\.objectbucket\.io$' | xargs kubectl delete
```

### The checks

Two Jobs run on each cluster on every install, upgrade and parameter change, from the `ghcr.io/kubevela/addon-migrate`
image (`migration.image` names a mirror's copy). They read, and never write.

- Before anything is applied, a check refuses a cluster where a Rook operator the addon didn't install already runs:
  two operators would fight over the same Ceph cluster. One from a plain `helm install` named `rook-ceph` in `rook-ceph`
  is taken over in place. See [Already running rook-ceph?](#already-running-rook-ceph).
- After the deploy, a check waits until each driver turned on has its controller plugin ready and its node plugin
  running on every node it should. Where a node plugin runs on no node at all, it says so, with a hint about taints.

A check that refuses keeps retrying, so the addon waits, unhealthy, until what it found is put right.
`vela status addon-rook-ceph -n vela-system` names the check that's waiting, such as `verify-1a2b3c4d5e is not healthy`,
and its Job's log on that cluster says why:

```shell
kubectl -n vela-system logs job/addon-rook-ceph-verify-1a2b3c4d5e
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/rook-ceph/parameters) page. Some to
know:

- `drivers` turns the block (`rbd`), filesystem (`cephfs`) and NFS (`nfs`) drivers on or off; the first two are on.
- `allowLoopDevices` lets Ceph use loop devices as disks, for test clusters only: a loop device's file sits on another
  disk, so its data is only as safe as that disk.
- `discoveryDaemon` runs Rook's disk discovery on every node, which only a cluster with `storage.allDevices` needs.
- `monitoring=true` lets each Ceph cluster with `monitoring` on make ServiceMonitors and alert rules for the prometheus
  addon.
- `resources`, `tolerations`, `nodeSelector` and `priorityClassName` place the Rook operator.
- `values` is merged over each chart's values, keyed by chart (`rook-ceph`, `ceph-csi-drivers`), winning over the
  parameters. Nothing checks it, so use it at your own risk.

## A Ceph cluster

The Ceph cluster, and the pools, filesystems and object stores on it, belong to the platform team: write them as
Applications in `vela-system`. Every Ceph object goes into `rook-ceph`, where Rook runs, whatever the Application's
namespace; the StorageClasses and VolumeSnapshotClasses are cluster-scoped, and KubeVela 1.12 lets an Application in
another namespace write those only when its Namespace allows them:

```shell
kubectl annotate namespace storage \
  app.oam.dev/allowed-cluster-scoped-types=StorageClass.v1.storage.k8s.io,VolumeSnapshotClass.v1.snapshot.storage.k8s.io
```

Buckets are the exception: a `bucket` component goes in the Application that uses it, in that app's namespace.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: ceph
  namespace: vela-system
spec:
  components:
    - name: ceph
      type: rook-ceph/v1alpha1/cluster
      properties:
        storage:
          nodes:
            - name: storage-1
              devices:
                - name: /dev/disk/by-id/nvme-SAMSUNG_MZQL23T8HCLS-00A07_S64HNE0T123456
            - name: storage-2
              devices:
                - name: /dev/disk/by-id/nvme-SAMSUNG_MZQL23T8HCLS-00A07_S64HNE0T123457
            - name: storage-3
              devices:
                - name: /dev/disk/by-id/nvme-SAMSUNG_MZQL23T8HCLS-00A07_S64HNE0T123458
    - name: ceph-block
      type: rook-ceph/v1alpha1/block-pool
      dependsOn: [ceph]
      properties:
        storageClass:
          name: ceph-block
```

Ceph takes a disk only when it's empty: no partitions, no filesystem. A disk named here that isn't is skipped, and the
OSD never appears. Three nodes with a disk each is the smallest cluster that keeps three copies on three hosts, as the
pools do by default.

### Disks

`storage` says which disks Ceph may take, one of three ways:

| `storage` | Disks | For |
| --- | --- | --- |
| `nodes` | the devices named on each node named | bare metal, where you know the disks; name them by `/dev/disk/by-id`, which survives a reboot |
| `deviceSets` | block-mode claims from a StorageClass, `count` of them, `size` each | a cloud, where disks are volumes: EBS, Persistent Disk, Azure Disk |
| `allDevices` | every empty disk on every node, or those matching `deviceFilter` | dedicated storage nodes only, and only with `confirm: true` |

`allDevices` is refused without `confirm: true`: any disk Rook finds empty becomes Ceph's, including one added to a
node later for something else.

### A test cluster on one node

Ceph wants three of everything. A test cluster on one node turns each down, and says so:

```yaml
      properties:
        mons: 1
        allowSingleMon: true
        mgrs: 1
        allowMultiplePerNode: true
        storage:
          nodes:
            - name: k3d-storage-server-0
              devices:
                - name: /dev/loop0
        cephConfig:
          global:
            osd_pool_default_size: "1"
            mon_warn_on_pool_no_redundancy: "false"
```

With `replicas: 1`, `allowSingleReplica: true` and `failureDomain: osd` on each pool, filesystem and object store, and
a block pool named `.mgr` for the managers' own data (`poolName: .mgr`, with both classes off). A loop device needs the
addon's `allowLoopDevices=true`. On k3d or kind, the node container needs the host's `/dev` and `/run/udev`, and Ceph's
disk scan needs a udev record for each block device, which a Docker Desktop VM doesn't keep.

The cluster's status says what Ceph says: `HEALTH_OK`, or `HEALTH_WARN` and `HEALTH_ERR` with the first check, such as
`HEALTH_WARN: AUTH_INSECURE_CLIENT_KEY_TYPE: 4 auth client entities with insecure key types`. That one comes from
`cephxKeyType: aes`, the default, which kernels before 7.0 need to mount; set `aes256k` where every node runs 7.0 or
later.

## Volumes

A `block-pool` makes ReadWriteOnce volumes; a `filesystem` makes ReadWriteMany ones, for pods on several nodes at once.
Each makes a StorageClass named after the component (or `storageClass.name`) for claims to use, and a
VolumeSnapshotClass for their snapshots:

```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: data
spec:
  accessModes: [ReadWriteOnce]
  storageClassName: ceph-block
  resources:
    requests:
      storage: 10Gi
---
apiVersion: snapshot.storage.k8s.io/v1
kind: VolumeSnapshot
metadata:
  name: data-before-upgrade
spec:
  volumeSnapshotClassName: ceph-block
  source:
    persistentVolumeClaimName: data
```

A StorageClass's parameters can't change once it's made, so the API server refuses an update that changes them: pick
the mounter and filesystem up front, or name a new class.

### Backups

Snapshots live in the same Ceph cluster as the volumes. For backups that outlive it, enable the
[velero addon](/addons/catalog/velero/) and give a pool `snapshotClass.velero: true`: velero's `scheduled-backup`
trait then snapshots the volumes through it, on a schedule, and copies them to object storage elsewhere.

## Object storage

An `object-store` runs Ceph's S3 gateway on a ClusterIP Service in `rook-ceph`, and makes a StorageClass that buckets
are claimed from. A `bucket` claims one, in the namespace of the Application it's in:

```yaml
    - name: invoices
      type: rook-ceph/v1alpha1/bucket
      properties:
        bucketClass: ceph-bucket
```

Rook writes the bucket's keys into a Secret named after the component, and its endpoint and name into a ConfigMap of
the same name, in the app's namespace: `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`, `BUCKET_HOST`, `BUCKET_PORT`
and `BUCKET_NAME`. A workload reads them with `envFrom`. KubeVela never sees the keys: no definition here renders a
credential, and none goes into an Application or its revisions.

An `object-user` is a user of the whole store, with its own keys, for a tool that makes buckets of its own (Loki,
Thanos, velero). Rook keeps its keys in `rook-ceph`, in the Secret its status names.

A `capability` on the object store, offering it to other addons as an S3 backend, comes once KubeVela's addon
capabilities exist.

## Deleting data

Ceph's data outlives every component by default:

| Deleting | Leaves |
| --- | --- |
| a `bucket` | nothing with `reclaimPolicy: Delete` on its class (the default): the bucket and every object in it go. `Retain` keeps them |
| a claim on a `block-pool` or `filesystem` | nothing with `reclaimPolicy: Delete`; `Retain` keeps the volume |
| a `block-pool` | Rook refuses while the pool holds a volume or a snapshot; the status says what's left |
| a `filesystem` or `object-store` | its pools and their data, in Ceph (`preserveFilesystemOnDelete`, `preservePoolsOnDelete`); Rook refuses while volumes, buckets or users remain |
| the `cluster` | Rook refuses while any pool, filesystem or store remains. Once it goes, every disk keeps its data, and each node keeps Ceph's state under `dataDirHostPath` |

So a cluster deleted by mistake can be brought back with the same disks and `dataDirHostPath`. To reuse the disks
instead, wipe them by hand, or delete the cluster with `wipeOnDelete`.

### wipeOnDelete

`wipeOnDelete` on the cluster component sets Rook's cleanup policy. When the component is then deleted, Rook:

- stops the cluster's daemons, and runs a Job on every node it used;
- deletes `dataDirHostPath` on each node: the monitors' database, the keys, the cluster's identity;
- zeroes the start of every disk the cluster's OSDs used (`sanitizeDisks` with `method: quick`), so Ceph's data on
  them can't be read back.

Nothing on those disks can be recovered afterwards. It still waits for every volume and pool to go first. To make it
impossible to switch on by accident, it's refused unless `wipeConfirmation` names the cluster:

```yaml
        wipeOnDelete: true
        wipeConfirmation: yes-really-destroy-data-of-ceph   # the component's name after "of-"
```

Rook stops changing a cluster once its cleanup policy is set, so set it only just before deleting it.

## Upgrading

Rook's patch releases come through `version`; a Rook minor needs the addon version that pairs its drivers chart. Ceph
upgrades through the cluster component's `cephImage`: Rook moves the daemons one at a time and refuses while the cluster
is `HEALTH_ERR`.

## Disabling

```shell
vela addon disable rook-ceph
```

The operator is what finalizes Ceph's objects, and the drivers are what unmount Ceph's volumes, so the addon refuses to
go while any CephCluster, pool, filesystem, object store or object user exists, or any volume is on Ceph. `vela addon
disable` itself refuses while an Application uses the definitions; past that, KubeVela keeps the addon's Application
deleting, with nothing removed, and its status says what's left:

```text
failed to delete resource /ConfigMap/local/rook-ceph/rook-ceph-in-use: configmaps "rook-ceph-in-use" is forbidden:
ValidatingAdmissionPolicy 'rook-ceph-in-use-persistentvolumes' with binding 'rook-ceph-in-use-persistentvolumes'
denied request: PersistentVolume pvc-ba602e5f-... is on Ceph (rook-ceph.rbd.csi.ceph.com): the rook-ceph addon is
still needed ...
```

Delete the claims and snapshots, then the Applications holding the Ceph components, and the disable finishes on its
own. The `rook-ceph` namespace and the CRDs stay, and so do a few objects Rook made there itself, such as its CSI
config and, after a wipe, the cleanup Job and its Secret. Once you won't enable the addon again:

```shell
kubectl delete namespace rook-ceph
```

## Already running rook-ceph?

See [Already running rook-ceph?](/addons/catalog/rook-ceph/already-running) for how the addon takes on an install it
didn't make.
