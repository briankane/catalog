The component makes a Barman Cloud Plugin `ObjectStore`: where Postgres clusters archive their WAL and keep their
backups. It's installed with the addon's `backups` on, which brings the plugin with it.

`destinationPath` is an S3 (`s3://`), Google Cloud Storage (`gs://`) or Azure Blob Storage (`https://`) location.
Each cluster archives under a folder of its own name, so many clusters can share one store. `endpointURL` points at
an S3 store other than AWS, such as MinIO or SeaweedFS; `endpointCA` names a Secret holding its CA where it isn't a
public one.

`credentials` takes no key's value. S3 keys, an Azure connection string or a Google service account key are read from
a Secret in the Application's namespace, which the component names, by key; `iamRole` and `googleWorkloadIdentity`
use the pod's own cloud identity instead.

Backups older than `retention` (30 days by default), and the WAL only they need, are deleted.

Its status names each cluster with backups in the store, and is unhealthy when a cluster's newest backup failed.

## Example

A store on an in-cluster MinIO, its keys in the `minio-backup` Secret:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: backups
  namespace: default
spec:
  components:
    - name: backups
      type: barman-cloud/v1alpha1/object-store
      properties:
        destinationPath: s3://postgres/
        endpointURL: http://minio.minio.svc:9000
        credentials:
          s3:
            secret: minio-backup
            accessKeyId: rootUser
            secretAccessKey: rootPassword
        retention: 14d
        compression: gzip
```
