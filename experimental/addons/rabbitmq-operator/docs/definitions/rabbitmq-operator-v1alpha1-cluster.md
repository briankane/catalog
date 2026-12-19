A RabbitMQ cluster on the series `version` names, 4.4 or 4.3, its image pinned so an addon upgrade never moves it.
Every feature flag is enabled, so the next minor is always a safe step. A NetworkPolicy keeps its AMQP ports to its
namespace and the namespaces `shareWith` lists, its HTTP API to its namespace and the topology operator, and
clustering to its own pods. TLS comes from a cert-manager issuer or a Secret you made.

It's protected from deletion until `deletionProtection` is turned off, as deleting it deletes its volumes and every
message on them. `replicas` must be odd unless `allowEvenReplicas` is set, and only goes up, or to 0 and back.

Its details give `host`, `amqpPort`, `managementPort`, `tls`, `version`, and `adminSecret`, the name of the Secret
holding its default user, an administrator.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: broker
  namespace: rabbitmq
spec:
  components:
    - name: events
      type: rabbitmq-operator/v1alpha1/cluster
      properties:
        version: "4.4"
        replicas: 3
        storage:
          size: 20Gi
        tls:
          issuer:
            name: platform-ca
        shareWith:
          - orders
```
