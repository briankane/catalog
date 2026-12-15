The trait gives a workload its own durable consumer on a stream, which NACK makes in NATS and keeps in step: where it
starts, which subjects it takes, how it acknowledges and how often it redelivers. The consumer is named for the
component unless `durableName` says otherwise, and goes with the workload: removing the trait, or the component,
deletes it from NATS.

It puts the stream's and the consumer's names into the workload's first container as `NATS_STREAM` and
`NATS_CONSUMER`, so the app binds to its own consumer without configuring one; `env: false` leaves the workload alone.
A consumer pulls by default; `deliverSubject` makes it push to a subject instead, with `deliverGroup` to share it
among replicas.

The stream can be in the same Application or another one: until it exists, the trait shows NATS's "stream not found".
Its status is the consumer's, never the workload's (a trait sees only what it makes), and says how it delivers and
acknowledges. Its details give the stream, the consumer and its filter subjects.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: order-worker
  namespace: shop
spec:
  components:
    - name: order-worker
      type: webservice
      properties:
        image: ghcr.io/example/order-worker:1.0.0
      traits:
        - type: nats/v1alpha1/consumer
          properties:
            stream: ORDERS
            filterSubjects: ["orders.created", "orders.paid"]
            ackWait: 30s
            maxDeliver: 5
            backoff: [1s, 5s, 30s]
```
