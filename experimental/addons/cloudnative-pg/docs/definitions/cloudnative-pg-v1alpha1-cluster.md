The component makes a CloudNativePG `Cluster`: a primary and, with `instances` above one, streaming replicas that take
over if it fails. Postgres comes from the addon's image catalog, by major (`postgresVersion`, 18 by default), so an
addon upgrade moves every cluster to the newest minor it pins, one instance at a time, replicas first.

A new cluster starts with one database and the role that owns it, both named `app` unless `bootstrap.initdb` says
otherwise. The operator generates the role's password into a Secret named for the cluster with `-app` after it
(`orders-db-app` below), with `username`, `password`, `host`, `port`, `dbname` and `uri` keys. Apps reach the
primary at `<name>-rw` and the replicas at `<name>-ro`, in the cluster's namespace. The superuser has no password
unless `superuserAccess` is on.

Its status reports how many instances are ready and which is primary, a failover while it happens, and WAL archiving
that fails, with the reason. Its details give the hosts and the Secret.

## Backups

`backup` archives WAL to an [`object-store`](/addons/catalog/cloudnative-pg/definitions/barman-cloud-v1alpha1-object-store)
component continuously, under a folder named for the cluster, so the cluster can be restored to any point in time.
Base backups come from a [`scheduled-backup`](/addons/catalog/cloudnative-pg/definitions/cloudnative-pg-v1alpha1-scheduled-backup)
trait, or a [`backup`](/addons/catalog/cloudnative-pg/definitions/cloudnative-pg-v1alpha1-backup) workflow step. Both
need the addon's `backups` on.

`bootstrap.recovery` starts a new cluster from another one's backups, to the latest WAL or to `targetTime`. A cluster
restored into the same store needs a `backup.serverName` of its own, or it would archive over the backups it came
from; that is refused.

## Example

A three-instance Postgres 17 cluster, its WAL archived to an object store, backed up every night at 02:00 UTC:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders
  namespace: default
spec:
  components:
    - name: backups
      type: barman-cloud/v1alpha1/object-store
      properties:
        destinationPath: s3://backups/postgres
        credentials:
          s3:
            secret: backup-s3
    - name: orders-db
      type: cloudnative-pg/v1alpha1/cluster
      dependsOn: [backups]
      properties:
        instances: 3
        postgresVersion: 17
        storage:
          size: 20Gi
        bootstrap:
          initdb:
            database: orders
            owner: orders
        backup:
          objectStore: backups
      traits:
        - type: cloudnative-pg/v1alpha1/scheduled-backup
          properties:
            schedule: 0 2 * * *
```
