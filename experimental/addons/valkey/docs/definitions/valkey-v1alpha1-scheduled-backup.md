The trait backs its Valkey up on a cron `schedule`, an RDB file per shard to a bucket in any S3-compatible store,
keeping the latest `keep` backups (7 by default) as objects in the cluster. Older ones go from the cluster; their
files stay in the bucket, for its lifecycle rules to expire. `suspend` pauses it.

The store's keys come from a Secret `credentials` names, as for the `valkey/v1alpha1/backup` step.

The status says when the last backup ran and when the next is due, and is unhealthy when the operator refuses the
schedule.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: sessions
  namespace: valkey
spec:
  components:
    - name: sessions
      type: valkey/v1alpha1/cluster
      properties:
        persistence: rdb
        keepVolumes: true
      traits:
        - type: valkey/v1alpha1/scheduled-backup
          properties:
            schedule: "0 3 * * *"
            bucket: valkey-backups
            endpoint: seaweedfs-s3.seaweedfs:8333
            insecure: true
            credentials:
              secret: backup-keys
  workflow:
    steps:
      - name: deploy
        type: deploy
      - name: backup-now
        type: valkey/v1alpha1/backup
        properties:
          cluster: sessions
          bucket: valkey-backups
          endpoint: seaweedfs-s3.seaweedfs:8333
          insecure: true
          credentials:
            secret: backup-keys
```
