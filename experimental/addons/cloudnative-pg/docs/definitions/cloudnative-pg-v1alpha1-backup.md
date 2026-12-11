The step backs up a cluster now, through the Barman Cloud Plugin, and waits until the backup completes, failing the
step if it fails: before a schema migration, say. Each run of the step takes a new backup, named for the cluster and
the run, unless `name` is given. It needs the addon's `backups` on, and the cluster's `backup` set.

The backup stays in the object store for the store's `retention`, whatever happens to the Application.

## Example

A backup of `orders-db` before the migration job runs:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders-release
  namespace: default
spec:
  components:
    - name: migrate
      type: task
      properties:
        image: ghcr.io/example/orders-migrate:2.4.0
  workflow:
    steps:
      - name: backup
        type: cloudnative-pg/v1alpha1/backup
        properties:
          cluster: orders-db
      - name: migrate
        type: apply-component
        properties:
          component: migrate
```
