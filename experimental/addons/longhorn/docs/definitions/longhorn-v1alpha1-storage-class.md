The component makes a StorageClass on Longhorn's driver, `driver.longhorn.io`, saying how many copies Longhorn keeps of
each volume, each on its own node, and whether one stays on the node the volume is used on. With `snapshotClass`, it
also makes a VolumeSnapshotClass, so a VolumeSnapshot of a claim on it is a Longhorn snapshot in the cluster (`snap`)
or a backup to the backup target (`bak`). Neither class is the cluster's default unless `default` says so.

It's refused outside `vela-system`: both classes are cluster-wide, and whoever writes one decides where every claim on
it keeps its data.

- `recurringJobs` names the recurring jobs, or groups, every volume of the class runs.
- `backupTarget` sends the class's backups to a target other than the default.
- `diskTags` and `nodeTags` keep its volumes on the disks and nodes Longhorn has tagged so.
- `encryption` encrypts every volume with dm-crypt, by a key in a Secret you make. The node reads it when it mounts a
  volume; the CSI controller never does, which is why the addon can leave it without Secret access.
- `dataLocality: strict-local` keeps one copy only, on the node the volume is used on, so it needs `replicas: 1`.

A StorageClass's parameters can't change once it's made, so the API server refuses an update that changes them: name a
new class instead.

The component is healthy once the class exists.

## Example

Two copies of each volume, one near its pod where it can be, on XFS, backed up through Kubernetes snapshots of type
`bak`, in the group `critical`:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: longhorn-fast
  namespace: vela-system
spec:
  components:
    - name: longhorn-fast
      type: longhorn/v1alpha1/storage-class
      properties:
        replicas: 2
        dataLocality: best-effort
        fsType: xfs
        recurringJobs:
          - name: critical
            group: true
        snapshotClass:
          type: bak
```
