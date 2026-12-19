# rook-ceph

Installs [Rook](https://rook.io/) `v1.21.5` and the Ceph CSI drivers paired with it, so a cluster can run
[Ceph](https://ceph.io/) on its nodes' disks: block volumes, a shared filesystem and S3 object storage, with snapshots.
The Ceph cluster and what it serves are Applications written with the addon's `rook-ceph/v1alpha1` definitions:
`cluster`, `block-pool`, `filesystem`, `object-store`, `bucket` and `object-user`.

It needs KubeVela 1.12 or later and Kubernetes 1.33 or later, and enables the snapshot-controller addon first unless
`snapshotController=existing` or `snapshots=false`.

## Install

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable rook-ceph
```

It installs on the hub alone by default; name other clusters with `--clusters`. No component is ever the default
StorageClass unless asked, and a cluster's disks are wiped on delete only with `wipeOnDelete` and a confirmation that
names it.

## Disable

```shell
vela addon disable rook-ceph
```

Refused while any Ceph cluster, pool, filesystem, object store, object user or Ceph volume exists. The `rook-ceph`
namespace and the CRDs are left behind. See the [guide](https://kubevela.io/addons/catalog/rook-ceph/guide) for the
details.
