The source reads the Service of the Thanos Query the thanos addon runs, and gives its in-cluster URL: a Prometheus API
over every cluster's metrics, for an app, an autoscaler's Prometheus trigger or a dashboard's data source. Reading it
from the Service, rather than writing the URL by hand, stops the Application before it deploys when the addon isn't
installed, or was installed into another namespace than `namespace` says.

Sources read the hub, and Query runs on the hub, so the URL only resolves there: deploy the components that use it to
the hub (`local`). An app on a spoke can't reach `thanos-query.monitoring.svc`; it reads its own cluster's Prometheus
through `prometheus/v1alpha1/endpoint` instead. A read is cached for a minute and never served stale. Reading a source
needs the Application's `app.oam.dev/cel-expressions` annotation.

## Example

An app on the hub that reports across every cluster:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: fleet-capacity
  namespace: platform
  annotations: {app.oam.dev/cel-expressions: "true"}
spec:
  sources:
    - name: thanos
      type: thanos/v1alpha1/endpoint
  components:
    - name: report
      type: worker
      properties:
        image: ghcr.io/example/capacity-report:1.0.0
        env:
          - name: PROMETHEUS_URL
            value: '$(source.thanos.url)'
  policies:
    - name: hub
      type: topology
      properties: {clusters: ["local"]}
```
