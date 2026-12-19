The component makes a CephObjectStore: Ceph's RADOS gateway, serving S3 on a ClusterIP Service in `rook-ceph`, and a
StorageClass that [`bucket`](/addons/catalog/rook-ceph/definitions/rook-ceph-v1alpha1-bucket) components claim buckets
from. Nothing exposes the gateway outside the cluster.

Deleting the component leaves the store's pools, and every object in them, in Ceph. Rook refuses to delete it while a
bucket or a user remains.

The component is healthy once Rook reports the store Ready. Its message and details give the endpoint inside the
cluster, `http://rook-ceph-rgw-<name>.rook-ceph.svc`.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: objects
  namespace: vela-system
spec:
  components:
    - name: objects
      type: rook-ceph/v1alpha1/object-store
      properties:
        gateway:
          instances: 2
        bucketClass:
          name: ceph-bucket
```
