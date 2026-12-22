The step backs a MySQL cluster up now, to the bucket its component names in `backup.s3`, and waits until it's stored: before a
schema migration, say. The cluster serves reads and writes throughout. The step's message names the backup, which the
[restore step](/addons/catalog/mysql/definitions/mysql-v1alpha1-restore) takes, and where it's stored.

Each run makes a new backup. Nothing deletes it: `keep` counts scheduled backups only, and deleting its
`PerconaServerMySQLBackup` leaves the data in the bucket, so clear old ones out of the bucket yourself. Delete the step's Application, not the object alone: KubeVela would make the
object again, and that takes another backup.

A backup waits for the cluster to be ready, and for another backup to finish. `timeout` is how long it waits to start.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-release
  namespace: mysql
spec:
  components:
    - name: migrate
      type: task
      properties:
        image: ghcr.io/acme/shop-migrations:1.5.0
  workflow:
    steps:
      - name: backup
        type: mysql/v1alpha1/backup
        properties:
          cluster: shop-db
      - name: migrate
        type: apply-component
        properties:
          component: migrate
```
