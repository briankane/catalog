A user on a RabbitMQ cluster and its permissions on each vhost. The topology operator generates its password, with the
component's name as the username, or takes both from a Secret you made with `username` and `password` keys, named in
`password.secret`. Either way it writes them to the Secret `<name>-user-credentials`, which an app reads by name, so no
password passes through the Application. The `administrator` tag needs `allowAdmin`.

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
