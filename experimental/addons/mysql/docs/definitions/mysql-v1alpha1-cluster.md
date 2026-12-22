The component runs MySQL 8.4 through the Percona Operator for MySQL: three members by default, one of them the primary,
behind two proxies. Clients connect to `<name>-haproxy` in the Application's namespace: port `3306` reaches the primary, and
`3307` a standby. The operator has to work in that namespace: see the addon's `namespaces` parameter.

Each user in `users` gets a Secret, `<name>-<user>`, made in the cluster by a Job, with its `username`, `password`, `host`, `port`,
`database` and `uri`. The component never holds a password. See
[Users and passwords](/addons/catalog/mysql/guide#users-and-passwords).

Three defaults are there to keep data:

- `deletionProtection` refuses deleting the cluster until it's turned off.
- `deleteVolumes` is off, so the volumes and Secrets outlive the cluster, and a new one of the same name takes them up.
- MySQL adds a hidden key to a table made without a primary key, as one with none can keep the cluster from
  [recovering](/addons/catalog/mysql/failover#when-every-member-has-stopped).

`backup` sets the bucket, and the schedule. Without a schedule, only the
[backup step](/addons/catalog/mysql/definitions/mysql-v1alpha1-backup) takes backups. **A restore loses what was written since the last
one.**

The name can be 22 characters at most, starting with a letter.

The status is healthy once every member and proxy is ready and every user can sign in. The operator doesn't report which
change it has acted on, so just after a change to a running cluster the status can stay healthy for a few seconds, until the
first member restarts. Its details give the `host`, `port`,
`readPort`, the users' `secrets`, the `caSecret` with the CA certificate, and MySQL's `version`.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders
  namespace: mysql
spec:
  components:
    - name: orders-db
      type: mysql/v1alpha1/cluster
      properties:
        storage:
          size: 50Gi
          class: fast
        resources:
          requests:
            cpu: "2"
            memory: 8Gi
          limits:
            memory: 8Gi
        users:
          - name: orders
            databases:
              - orders
          - name: reporting
            databases:
              - orders
            grants:
              - SELECT
        shareWith:
          - reports
        backup:
          s3:
            bucket: orders-backups
            endpoint: http://seaweedfs-s3.seaweedfs.svc:8333
            credentials:
              secret: orders-backup-s3
          schedule: "0 */6 * * *"
          keep: 28
```
