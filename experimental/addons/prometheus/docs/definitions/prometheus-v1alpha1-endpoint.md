The source reads the Service of the Prometheus, or the Alertmanager, the prometheus addon runs, and gives its
in-cluster URL, for an app, an autoscaler's Prometheus trigger or a dashboard's data source. Reading it from the
Service, rather than writing the URL by hand, stops the Application before it deploys when the addon isn't
installed, or was installed into another namespace than `namespace` says.

Sources read the hub. The addon installs into the same namespace, with the same Service names, on every cluster, so
the URL holds on each cluster the Application deploys to. A read is cached for a minute and never served stale.
Reading a source needs the Application's `app.oam.dev/cel-expressions` annotation.

## Example

An app that queries Prometheus, given its URL:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: capacity-report
  namespace: default
  annotations: {app.oam.dev/cel-expressions: "true"}
spec:
  sources:
    - name: prom
      type: prometheus/v1alpha1/endpoint
  components:
    - name: report
      type: worker
      properties:
        image: ghcr.io/example/capacity-report:1.0.0
        env:
          - name: PROMETHEUS_URL
            value: '$(source.prom.url)'
```
