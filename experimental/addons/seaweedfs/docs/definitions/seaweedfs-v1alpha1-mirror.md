The step copies buckets from one S3-compatible store to another, with [rclone](https://rclone.org/) in a Job in the
Application's namespace, and waits for it. It was built for moving off MinIO, but either side can be any store that
speaks S3: MinIO, SeaweedFS, Ceph's object gateway, or a cloud provider's. When the copy is done it checks it, and
the step's message says how many buckets, objects and bytes it carried and whether the check found any difference.
Any difference fails the step.

The destination is either another S3 store (`destination.s3`) or a bucket made by a `seaweedfs/v1alpha1/bucket`
component in the same namespace (`destination.seaweedfs`), which the step writes with the key the operator made for
that bucket.

Each store's key is a Secret in the Application's namespace, named in `credentials`. The Job mounts it and rclone
reads it as it starts, so the key is never written into the step, the Job, the Application or anything KubeVela
records. The Job has no service account token, as it never talks to the Kubernetes API.

`copy`, the default, adds and updates objects and deletes nothing, so it's safe to run while the source is still in
use. `sync` also deletes anything at the destination that the source doesn't have: use it for the last pass of a
move, once nothing else writes there. Any change to the Application restarts its workflow, so every mirror step in
it runs again, copying only what changed since.

## Examples

Every bucket on a MinIO Tenant, each into a bucket of the same name on Ceph's object gateway, made where missing:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: leave-minio
  namespace: storage
spec:
  components: []
  workflow:
    steps:
      - name: copy
        type: seaweedfs/v1alpha1/mirror
        properties:
          source:
            endpoint: https://minio.minio-tenant.svc
            credentials:
              secret: minio-keys
            ca:
              secret: minio-ca
          destination:
            s3:
              endpoint: http://rook-ceph-rgw-store.rook-ceph.svc
              credentials:
                secret: ceph-keys
                accessKeyIdKey: AWS_ACCESS_KEY_ID
                secretAccessKeyKey: AWS_SECRET_ACCESS_KEY
```

One bucket into a SeaweedFS bucket component, copied while the old store is in use, then synced once its clients
have moved:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: photos
  namespace: shop
spec:
  components:
    - name: files
      type: seaweedfs/v1alpha1/cluster
    - name: photos
      type: seaweedfs/v1alpha1/bucket
      properties:
        cluster:
          name: files
  workflow:
    steps:
      - name: store
        type: deploy
      - name: copy
        type: seaweedfs/v1alpha1/mirror
        properties:
          source:
            endpoint: https://minio.minio-tenant.svc
            buckets: ["photos"]
            credentials:
              secret: minio-keys
          destination:
            seaweedfs:
              bucket: photos
```

For the final pass, change `copy` to `sync` once the clients write to the new store. The change restarts the
workflow, so the step runs again.

## Reading the result

The step's message reads like `3 buckets, 1000 objects (52428800 bytes): 1000 copied, verified, no differences`. If
it fails, the message says why, in rclone's words; the whole log is in the Job's pod:

```shell
kubectl -n <namespace> logs -l seaweedfs.oam.dev/step=mirror --tail=-1
```

The Job and its pod stay for a day after they finish, then go.
