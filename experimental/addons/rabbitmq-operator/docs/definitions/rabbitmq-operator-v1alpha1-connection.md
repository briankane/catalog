The source reads a RabbitMQ cluster that another component, or another Application, runs, and gives how to reach it:
its Service's `host`, its `amqpPort` and `managementPort` (the TLS ports when it serves TLS only), whether it serves
`tls`, its `caSecret`, its RabbitMQ `version`, whether it's `ready`, and `adminSecret`, the name of its default user's
Secret. It reads no password: an app reads its own from its user's Secret, by name.

A read is cached for a minute, and a failed read serves the last good one. Sources read the hub, so the cluster must
run there. Reading a source needs the Application's `app.oam.dev/cel-expressions` annotation.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders-api
  namespace: orders
  annotations: {app.oam.dev/cel-expressions: "true"}
spec:
  sources:
    - name: broker
      type: rabbitmq-operator/v1alpha1/connection
      properties:
        name: events
        namespace: rabbitmq
  components:
    - name: orders-api
      type: webservice
      properties:
        image: ghcr.io/example/orders-api:1.0.0
        env:
          - name: AMQP_HOST
            value: '$(source.broker.host)'
          - name: AMQP_PORT
            value: '$(source.broker.amqpPort)'
          - name: AMQP_USERNAME
            valueFrom:
              secretKeyRef:
                name: orders-api-user-credentials
                key: username
          - name: AMQP_PASSWORD
            valueFrom:
              secretKeyRef:
                name: orders-api-user-credentials
                key: password
```
