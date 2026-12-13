The trait makes a PodMonitor named for the component, selecting its pods by the `app.oam.dev/component` label
KubeVela's workloads put on them, and scrapes each pod on `port`, a container port's name or its number. The container
must declare that port, as a `webservice`'s `ports` do: Prometheus only finds the ports a pod declares, so a `worker`,
which declares none, isn't scraped. It suits a component with no Service, and replicas that need scraping one by one
rather than through a Service. For a component with a Service,
[`service-monitor`](/addons/catalog/prometheus/definitions/prometheus-v1alpha1-service-monitor) does the same.

It goes on any component type, not only KubeVela's own: an operator's kind, such as KubeRay's `RayCluster`, `RayJob`
or `RayService`, fits too, as long as its pods carry the component's label or the ones `selector` names.
`podTargetLabels` copies pod labels onto every series scraped, with each `.` and `/` turned into `_`, so `ray.io/cluster`
becomes `ray_io_cluster`, the label KubeRay's Grafana dashboards filter on.

For an endpoint behind auth, `bearerToken` or `basicAuth` names a Secret in the component's namespace and its keys. The
PodMonitor carries only that name and those keys, never the credential, and Prometheus reads the Secret itself.

Its status names each Prometheus that took the PodMonitor, and turns unhealthy with the reason when one refuses it.

## Examples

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

A Ray cluster with token auth on, which covers the metrics port too. `authSecret` gives every cluster one token in a
Secret of a known name, under the key `auth_token`, so the PodMonitor can send it; each series carries `ray_io_cluster`
for KubeRay's dashboards:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: ray-lab
  namespace: ml-team
spec:
  components:
    - name: lab
      type: kuberay/v1alpha1/ray-cluster
      properties:
        authSecret: ray-token
      traits:
        - type: prometheus/v1alpha1/pod-monitor
          properties:
            port: metrics
            podTargetLabels:
              - ray.io/cluster
            bearerToken:
              secret: ray-token
              key: auth_token
```
