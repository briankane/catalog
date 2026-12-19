A queue on a RabbitMQ cluster: a durable quorum queue by default, replicated across the cluster's nodes, or a classic
queue or a stream. Bind it to exchanges with the `rabbitmq-operator/v1alpha1/binding` trait. Deleting the component
leaves the queue and its messages on the broker, unless `deletionPolicy` is `delete`, which drops them.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders-messaging
  namespace: orders
spec:
  components:
    - name: orders
      type: rabbitmq-operator/v1alpha1/exchange
      properties:
        cluster:
          name: events
          namespace: rabbitmq
    - name: orders-created
      type: rabbitmq-operator/v1alpha1/queue
      properties:
        cluster:
          name: events
          namespace: rabbitmq
      traits:
        - type: rabbitmq-operator/v1alpha1/binding
          properties:
            bindings:
              - exchange: orders
                routingKey: order.created
    - name: orders-api
      type: rabbitmq-operator/v1alpha1/user
      properties:
        cluster:
          name: events
          namespace: rabbitmq
        permissions:
          - vhost: /
            read: ^orders
            write: ^orders
```
