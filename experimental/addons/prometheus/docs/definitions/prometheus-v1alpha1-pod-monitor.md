The trait makes a PodMonitor named for the component, selecting its pods by the `app.oam.dev/component` label
KubeVela's workloads put on them, and scrapes each pod on `port`, a container port's name or its number. The container
must declare that port, as a `webservice`'s `ports` do: Prometheus only finds the ports a pod declares, so a `worker`,
which declares none, isn't scraped. It suits a component with no Service, and replicas that need scraping one by one
rather than through a Service. For a component with a Service,
[`service-monitor`](/addons/catalog/prometheus/definitions/prometheus-v1alpha1-service-monitor) does the same.

Its status names each Prometheus that took the PodMonitor, and turns unhealthy with the reason when one refuses it.

## Example

A billing service declaring its metrics port by name, with no Service:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: billing
  namespace: default
spec:
  components:
    - name: billing
      type: webservice
      properties:
        image: quay.io/brancz/prometheus-example-app:v0.5.0
        ports:
          - port: 8080
            name: metrics
      traits:
        - type: prometheus/v1alpha1/pod-monitor
          properties:
            port: metrics
```
