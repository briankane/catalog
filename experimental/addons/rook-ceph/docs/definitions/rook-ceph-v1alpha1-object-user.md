The component makes a CephObjectStoreUser in `rook-ceph`: an S3 user of a whole object store, with keys of its own, for
a tool that makes and manages its own buckets. For one bucket for an app, use a
[`bucket`](/addons/catalog/rook-ceph/definitions/rook-ceph-v1alpha1-bucket) instead.

Rook writes the user's keys and the store's endpoint into a Secret in `rook-ceph`, `rook-ceph-object-user-<store>-<name>`,
which the component's status names. KubeVela never sees the keys. `capabilities` gives the user admin rights over the
store's own APIs, and `quotas` limits what it may store.

The component is healthy once Rook reports the user Ready.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: loki-storage
  namespace: vela-system
spec:
  components:
    - name: loki
      type: rook-ceph/v1alpha1/object-user
      properties:
        store: objects
        quotas:
          maxSize: 500G
```
