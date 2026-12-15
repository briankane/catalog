The component makes a JetStream stream on the addon's NATS: the subjects it takes messages on, how long it keeps them
and on how many servers. NACK creates it in NATS and keeps it in step with the component, so a change to `maxAge` or
`subjects` reaches the stream on the next deploy.

The stream is named for the component unless `name` says otherwise, such as `ORDERS`; a stream name can't hold dots,
spaces, `*` or `>`. `replicas` of 3 or 5 need the addon's `replicas` at least that high: on fewer servers, NATS
refuses it with "insufficient resources", which the status shows. `mirror` copies another stream in place of
`subjects`, and `sources` adds other streams' messages to this one.

The stream, and every message in it, is kept in NATS when the component or its Application goes, so a deleted
Application loses nothing, and deploying it again takes the stream up where it was. `keep: false` deletes it with
them. With the addon's `auth` on, `account` names the `account` component NACK connects with.

Its status is healthy once NACK reports the stream made at its latest change, and says what it holds; until then it
gives NATS's error. Its details give the stream's name, subjects, storage, replicas and account.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders
  namespace: shop
spec:
  components:
    - name: orders
      type: nats/v1alpha1/stream
      properties:
        name: ORDERS
        subjects: ["orders.>"]
        replicas: 3
        retention: workqueue
        maxAge: 72h
        maxBytes: 10Gi
        duplicateWindow: 2m
```
