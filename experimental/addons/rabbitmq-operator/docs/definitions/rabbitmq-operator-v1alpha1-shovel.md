A shovel on a RabbitMQ cluster, moving messages from a queue or exchange on one broker to a queue or exchange on
another, such as from an old cluster to its replacement. Both brokers' AMQP URIs come from one Secret you made, holding
`srcUri` and `destUri`, so no password passes through the Application. The cluster running it needs the
`rabbitmq_shovel` plugin. With `ackMode: on-confirm`, the default, a message leaves the source only once the
destination has confirmed it.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: move-events
  namespace: rabbitmq
spec:
  components:
    - name: move-orders
      type: rabbitmq-operator/v1alpha1/shovel
      properties:
        cluster:
          name: events-44
        uriSecret: move-events-uris
        source:
          queue: orders
        destination:
          queue: orders
```
