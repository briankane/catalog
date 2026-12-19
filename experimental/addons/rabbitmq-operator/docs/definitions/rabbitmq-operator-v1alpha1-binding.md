Binds a queue component to one or more exchanges, each with a routing key, on the queue's own cluster and vhost.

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
