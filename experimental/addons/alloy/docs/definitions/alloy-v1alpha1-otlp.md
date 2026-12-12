The trait points the component's OpenTelemetry SDK at the Alloy on its pod's node, when the addon runs `traces`. It
sets the SDK's standard environment on every container, or those `containers` names: the endpoint
(`http://alloy.alloy.svc:4317` over gRPC, `4318` over HTTP), the protocol, `OTEL_SERVICE_NAME` (the component's name
unless `serviceName` says otherwise) and `service.namespace` as the Application's name. Alloy adds the pod's
Kubernetes attributes and forwards the spans to the addon's `traces.url`. Metrics and logs exporters are set to `none`,
as Alloy forwards traces alone.

It changes the pod template, so the pods roll. The app needs an OpenTelemetry SDK that reads the standard environment;
one without uses the opentelemetry-operator addon's `auto-instrument` instead. The trait writes nothing of its own, so
its status says where the traces go, not that they arrive: the Alloy UI's `otelcol.receiver.otlp` component counts them.

`alloyNamespace` follows the addon's `namespace`, where that isn't `alloy`.

## Example

Jaeger's HotROD demo, whose SDK speaks OTLP over HTTP:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: hotrod
  namespace: team-web
spec:
  components:
    - name: hotrod
      type: webservice
      properties:
        image: jaegertracing/example-hotrod:1.76.0
        args: [all]
        ports:
          - port: 8080
            expose: true
      traits:
        - type: alloy/v1alpha1/otlp
          properties:
            protocol: http/protobuf
```
