The component makes a JetStream object store on the addon's NATS, for files and blobs larger than a message, which
NACK creates and keeps in step. Apps put and get objects with any NATS client's object store API.

The store is named for the component unless `bucket` says otherwise, in letters, digits, `-` and `_`. `ttl` expires
objects after that long, and `maxBytes` caps the store. The store and its objects are kept in NATS when the component
or its Application goes, unless `keep` is false.

It needs NACK in control-loop mode, as the addon runs it. Its status is healthy once NACK reports the store made at
its latest change; until then it gives NATS's error. Its details give the store's name and account.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-assets
  namespace: shop
spec:
  components:
    - name: assets
      type: nats/v1alpha1/object-store
      properties:
        replicas: 3
        maxBytes: 20Gi
        compression: true
```
