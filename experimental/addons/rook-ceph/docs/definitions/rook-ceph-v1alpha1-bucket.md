The component claims an S3 bucket from an object store's bucket class, in the namespace of the Application it's in.
Rook makes the bucket, then writes its keys into a Secret, and its endpoint and name into a ConfigMap, both named after
the component and next to it: `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`, `BUCKET_HOST`, `BUCKET_PORT` and
`BUCKET_NAME`. KubeVela never sees the keys.

Without `name`, the bucket's name is the component's with a random suffix, so it's unique across the store. Deleting
the component deletes the bucket and every object in it, unless its class keeps them (`reclaimPolicy: Retain` on the
object store's `bucketClass`).

The component is healthy once the claim is Bound. Its details name the bucket, the Secret and the ConfigMap.

## Example

A bucket for the orders app, whose pods read the Secret and the ConfigMap with `envFrom`:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders
  namespace: shop
spec:
  components:
    - name: invoices
      type: rook-ceph/v1alpha1/bucket
      properties:
        bucketClass: ceph-bucket
        maxSize: 10G
```
