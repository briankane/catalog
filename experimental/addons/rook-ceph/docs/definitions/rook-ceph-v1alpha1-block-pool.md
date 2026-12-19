The component makes a replicated CephBlockPool, a StorageClass for ReadWriteOnce claims on it through Rook's RBD
driver, and a VolumeSnapshotClass for their snapshots. Neither class is the cluster's default unless
`storageClass.default` says so.

A node maps a volume through the kernel's `rbd` module, or with `storageClass.mounter: rbd-nbd` in user space, for nodes
without it. A StorageClass's parameters can't change once it's made, so choose the mounter and filesystem up front.

Each copy of an object goes to a different `failureDomain`, a host by default, so `replicas: 3` needs three hosts with
OSDs. One replica is refused without `allowSingleReplica`. `poolName: .mgr` makes the pool Ceph's managers keep their
own data in, for a cluster that must set its size, such as a test cluster on one OSD.

The component is healthy once Rook reports the pool Ready. While it's being deleted, its message gives what Rook says
is left in it.

## Example

A pool for databases, its snapshots labelled for velero, and its volumes kept when their claims go:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: ceph-block
  namespace: vela-system
spec:
  components:
    - name: ceph-block
      type: rook-ceph/v1alpha1/block-pool
      properties:
        storageClass:
          reclaimPolicy: Retain
          fsType: xfs
        snapshotClass:
          velero: true
```
