The step backs up a Vitess cluster now, every shard of a keyspace or of the whole cluster, to the backup location its
cluster component sets in `backup`, and waits until each backup is done: before a schema change, say, or a reshard.
A shard is backed up from a replica, which stops serving while it does; `allowPrimary` lets the primary take it where
a shard has no other replica.

It fails at once on a cluster with no `backup` set, and on a keyspace with no shards. It runs `vtctldclient` in a Job
beside the cluster, as the `vitess/v1alpha1/schema` step does. For backups on a schedule, use the cluster component's
`backup.schedules` instead.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders
  namespace: vitess
spec:
  components:
    - name: orders
      type: vitess/v1alpha1/cluster
      properties:
        version: "24"
        users:
          secret: orders-users
        keyspaces:
          - name: commerce
        backup:
          location:
            s3:
              bucket: vitess-backups
              endpoint: http://seaweedfs-s3.storage.svc:8333
              pathStyle: true
              credentials:
                secret: orders-s3
  workflow:
    steps:
      - name: deploy
        type: deploy
      - name: backup
        type: vitess/v1alpha1/backup
        properties:
          cluster: orders
          keyspace: commerce
