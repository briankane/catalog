A policy on a RabbitMQ cluster, setting keys such as `max-length` or `message-ttl` on every queue or exchange whose
name matches `pattern`. `ha-*` keys are refused: RabbitMQ 4 removed classic queue mirroring, so use quorum queues.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders-messaging
  namespace: orders
spec:
  components:
    - name: orders-limits
      type: rabbitmq-operator/v1alpha1/policy
      properties:
        cluster:
          name: events
          namespace: rabbitmq
        pattern: ^orders\.
        definition:
          max-length: 100000
          overflow: reject-publish
```
