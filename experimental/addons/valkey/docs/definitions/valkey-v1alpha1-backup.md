The step backs a Valkey up now, an RDB file per shard, to a bucket in any S3-compatible store, and waits until the
backup is stored: before an upgrade or a move, say. It fails with the operator's reason when the backup fails. Each
run makes a new ValkeyBackup, named for the cluster and the run, which the step reports, and which a new cluster
component loads through `restore`.

The store's keys come from a Secret `credentials` names, in the Valkey's namespace, under `AWS_ACCESS_KEY_ID` and
`AWS_SECRET_ACCESS_KEY`; without one, the backup Job runs as `serviceAccount`, for a store that trusts it. The step
waits as long as the backup takes: give it a `timeout` of its own to bound it.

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
