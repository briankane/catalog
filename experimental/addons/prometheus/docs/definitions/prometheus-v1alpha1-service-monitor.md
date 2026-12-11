The trait makes a ServiceMonitor named for the component, selecting the Services KubeVela labelled for it
(`app.oam.dev/name` and `app.oam.dev/component`), and scrapes the one port named in `port`. A `webservice` names each
port `port-<number>` unless the port sets its own `name`, and only exposes a Service for a port with `expose: true`.
Prometheus labels each series with `job` set to the Service's name.

Every Service carrying those labels is selected, including one a trait such as `expose` made for the same pods, so
pick a port name only one of them serves, or set `selector`. For pods with no Service, use
[`pod-monitor`](/addons/catalog/prometheus/definitions/prometheus-v1alpha1-pod-monitor).

Its status names each Prometheus that took the ServiceMonitor; one that refused it, for a timeout longer than the
interval say, turns it unhealthy with the reason. The status sees the ServiceMonitor, not the targets behind it: a
port with no `/metrics` behind it is accepted, and shows as down on Prometheus's Targets page.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: storefront
  namespace: default
spec:
  components:
    - name: catalog
      type: webservice
      properties:
        image: quay.io/brancz/prometheus-example-app:v0.5.0
        ports:
          - port: 8080
            expose: true
      traits:
        - type: prometheus/v1alpha1/service-monitor
          properties:
            port: port-8080
            interval: 15s
```
