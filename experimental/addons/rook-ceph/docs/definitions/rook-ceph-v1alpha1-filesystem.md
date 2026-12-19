The component makes a CephFilesystem, with its metadata servers and one data pool, a StorageClass for ReadWriteMany
claims through Rook's CephFS driver, and a VolumeSnapshotClass. Each claim is a subvolume of the filesystem, which pods
on any node can mount at once.

A node mounts through the kernel's `ceph` module, or with `storageClass.mounter: fuse` through `ceph-fuse`, for nodes
without it. Deleting the component leaves the filesystem's pools, and the data in them, in Ceph.

The component is healthy once Rook reports the filesystem Ready, its metadata servers running.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: ceph-filesystem
  namespace: vela-system
spec:
  components:
    - name: ceph-filesystem
      type: rook-ceph/v1alpha1/filesystem
      properties:
        activeMDS: 2
        storageClass:
          name: shared
```
