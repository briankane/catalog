The component makes a Longhorn recurring job in `longhorn-system`: a backup, a snapshot, a clean-up of the snapshots
Longhorn made by itself, or a filesystem trim, on a cron schedule. A volume runs it when its StorageClass or its claim
names the job or one of its `groups`; the group `default` takes every volume that names no job or group of its own.

`retain` keeps that many snapshots or backups of each volume, the oldest removed first, and a backup or snapshot job
keeping none is refused. On Longhorn 1.13, `retentionPolicy: age-based` with `retainAge` keeps those younger than the
age instead. `fullBackupInterval` makes every so many backups a full one rather than incremental.

It's refused outside `vela-system`, since a job takes any volume that names it. The schedule is in the managers' time
zone, UTC unless set.

The component is healthy once the job exists; its message counts the runs Longhorn has made. Whether each backup
worked shows on the volume, in Longhorn.

## Example

A backup every night at 02:00, keeping fourteen of each volume, for the volumes of the `critical` group:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: longhorn-jobs
  namespace: vela-system
spec:
  components:
    - name: nightly-backup
      type: longhorn/v1alpha1/recurring-job
      properties:
        task: backup
        cron: "0 2 * * *"
        retain: 14
        groups:
          - critical
```
