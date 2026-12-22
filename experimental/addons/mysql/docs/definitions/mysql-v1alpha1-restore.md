The step puts a MySQL cluster back to a backup, in place, and waits until it serves again. **The cluster is down while it
runs, and everything written since the backup is lost.** `confirm` must repeat the cluster's name, or the step fails and changes
nothing.

`from` is a backup's name, from `kubectl get ps-backup`, or its place in the bucket, such as
`s3://shop-backups/shop-db-2026-12-22-02:00:00-full`, for one with no object left. The cluster's component must
have `backup.s3` set to that bucket.

A step that fails says whether the cluster was touched. `refused` means nothing changed: the backup isn't there, say.
`failed` means the cluster was already stopped, and stays stopped: its Job's log says why, and another run of the step
starts again.

Once it has finished, the step takes the backup out of its `PerconaServerMySQLRestore`, and notes it in the
`mysql.oam.dev/restored-from` annotation. KubeVela makes an object a step made again if someone deletes it, and one still holding its
backup would restore the live cluster a second time. A copy made again reads `Error`, and changes nothing.

A backup holds MySQL's users as they were. The step ends by having the operator make every user in the cluster's list again,
from its Secret, by deleting its record of them, `<cluster>-internal-custom-users`.

A backup needs the operator's own passwords from when it was taken: see
[Restoring](/addons/catalog/mysql/guide#restoring).

Keep the restore in an Application of its own. In the workflow of the Application that deploys the database, it runs again each time
that Application changes.

## Example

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
          from: cron-shop-db-main-20261222020000-1a2b3
          confirm: shop-db
```
