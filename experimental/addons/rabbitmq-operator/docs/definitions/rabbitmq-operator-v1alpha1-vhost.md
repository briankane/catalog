A virtual host on a RabbitMQ cluster, its queues quorum queues by default. Deleting the component leaves the vhost,
and every queue and message in it, on the broker, unless `deletionPolicy` is `delete`. A cluster in another namespace
must list the component's namespace in its `shareWith`.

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
      type: rabbitmq-operator/v1alpha1/vhost
      properties:
        cluster:
          name: events
          namespace: rabbitmq
```
