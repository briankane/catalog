The trait makes a PodMonitor named for the component, selecting its pods by the `app.oam.dev/component` label
KubeVela's workloads put on them, and scrapes each pod on `port`, a container port's name or its number. It suits a
worker or a job with no Service, and a Deployment whose replicas need scraping one by one rather than through a
Service. For a component with a Service,
[`service-monitor`](/addons/catalog/prometheus/definitions/prometheus-v1alpha1-service-monitor) does the same.

Its status names each Prometheus that took the PodMonitor, and turns unhealthy with the reason when one refuses it.

## Example

A worker serving metrics on a port it names, with no Service:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: default
spec:
  components:
    - name: billing-worker
      type: worker
      properties:
        image: quay.io/brancz/prometheus-example-app:v0.5.0
      traits:
        - type: prometheus/v1alpha1/pod-monitor
          properties:
            port: 8080
```
