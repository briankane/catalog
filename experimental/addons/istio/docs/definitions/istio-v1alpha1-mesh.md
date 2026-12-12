## Example

The shop's web front end in the ambient mesh, its traffic through the waypoint `shop-waypoint` in the same namespace,
so an `istio/v1alpha1/authorization-policy` at `waypoint` can rule on its HTTP requests:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: web
      type: webservice
      properties:
        image: stefanprodan/podinfo:6.9.2
        ports:
          - port: 9898
            expose: true
      traits:
        - type: istio/v1alpha1/mesh
          properties:
            waypoint: shop-waypoint
```

The trait labels the pod template `istio.io/dataplane-mode: ambient` and `istio.io/use-waypoint: shop-waypoint`, and the
component's Service `istio.io/use-waypoint`, since traffic to a Service uses a waypoint only when the Service says so.
The pods roll once to take the labels.

## Sidecars

On an addon enabled with `dataPlane=sidecar`, or for a pod that needs a sidecar in an ambient install, set `mode:
sidecar`. The sidecar comes from the revision tag `revision` names: `default`, or `canary` while the addon runs a
canary control plane, which is how a workload moves to a new Istio minor (see
[Canary upgrades](/addons/catalog/istio/canary-upgrades)).

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders
  namespace: orders
spec:
  components:
    - name: orders
      type: webservice
      properties:
        image: stefanprodan/podinfo:6.9.2
      traits:
        - type: istio/v1alpha1/mesh
          properties:
            mode: sidecar
            revision: canary
            holdApplicationUntilProxyStarts: true
            excludeOutboundPorts: [5432]
```

`proxyResources`, `excludeInboundPorts`, `excludeOutboundPorts` and `holdApplicationUntilProxyStarts` are the
sidecar's, and refused in any other mode, as are `revision` outside sidecar mode and `waypoint` outside ambient.

`mode: none` keeps the component out of the mesh whatever its namespace's labels say.

The trait's status says what it asked for: whether the pods made it into the mesh shows in Istio, with
`istioctl ztunnel-config workloads` in ambient mode, or as a second container with a sidecar.
