The component makes a JetStream key-value bucket on the addon's NATS, which NACK creates and keeps in step: how many
values it keeps per key, for how long, and on how many servers. Apps read and write it with any NATS client's
key-value API, and can watch a key for changes.

The bucket is named for the component unless `bucket` says otherwise, in letters, digits, `-` and `_`. `history`
keeps that many values per key, the latest and those before it, up to 64. Like a stream, the bucket and its values
are kept in NATS when the component or its Application goes, unless `keep` is false.

It needs NACK in control-loop mode, as the addon runs it. Its status is healthy once NACK reports the bucket made at
its latest change; until then it gives NATS's error. Its details give the bucket's name and account.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-config
  namespace: shop
spec:
  components:
    - name: config
      type: nats/v1alpha1/key-value
      properties:
        history: 5
        ttl: 24h
        maxValueSize: 64Ki
```
