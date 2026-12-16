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

## Roles and setup SQL

An app that wants more than the one owner role, such as a schema owned by a role nobody signs in as and a read-write
role that can't change it, gets them from `postInitSQL` and `roles`:

- `postInitSQL` runs once, as the superuser, in the app database when the cluster is first made: group roles,
  schemas, default privileges. It never runs again, so a change to it after that does nothing, and a cluster restored
  from backups refuses it. Never put a password in it: it is part of the Application.
- `roles` are kept in step by the operator for the cluster's whole life. A role that signs in gets a password, made
  once by a Job in the cluster's namespace, in a Secret of its own: the cluster's name and the role's, with dashes
  for underscores, unless `secret` names it. The Secret is the `basic-auth` type the operator reads the password from,
  with a `uri` key as well: the whole connection string to the app database through `<name>-rw`, for apps that take
  one string. A Secret that is already there is kept as it is.

The operator lets no role but the owner connect to the app database, so each sign-in role in `roles` is made with
the cluster and given `CONNECT` there, ahead of `postInitSQL`. A sign-in role added once the cluster is running needs
the grant by hand: `GRANT CONNECT ON DATABASE app TO <role>`, as the superuser.

The connection strings ask for TLS (`sslmode=require`), so the traffic is encrypted, but don't check the server's
certificate, which an app could only do with the cluster's CA mounted. The cluster is healthy once the operator has
made every role; until then its status names the role it waits on, or why it can't make it.

A schema with an owner role and a read-write role, each signed in to by a user of its own:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders
  namespace: default
spec:
  components:
    - name: orders-db
      type: cloudnative-pg/v1alpha1/cluster
      properties:
        postInitSQL:
          - CREATE ROLE orders_owner NOLOGIN
          - CREATE ROLE orders_rw NOLOGIN
          - CREATE SCHEMA orders AUTHORIZATION orders_owner
          - GRANT USAGE ON SCHEMA orders TO orders_rw
          - ALTER DEFAULT PRIVILEGES FOR ROLE orders_owner IN SCHEMA orders GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO orders_rw
        roles:
          - name: orders_owner_user
            inherit: false
            inRoles: [orders_owner]
          - name: orders_rw_user
            inherit: false
            inRoles: [orders_rw]
```

The app's migrations connect with `uri` from `orders-db-orders-owner-user` and `SET ROLE orders_owner`; its queries
with `uri` from `orders-db-orders-rw-user` and `SET ROLE orders_rw`.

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
