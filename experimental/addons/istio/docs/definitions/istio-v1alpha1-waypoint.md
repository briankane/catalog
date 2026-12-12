## Example

A waypoint for the `shop` namespace, taking traffic to the Services that use it, for HTTP rules in ambient mode:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-waypoint
  namespace: shop
spec:
  components:
    - name: shop-waypoint
      type: istio/v1alpha1/waypoint
```

The waypoint is a Gateway of class `istio-waypoint`, which istiod runs as a Deployment and Service of the same name.
It takes traffic only for what opts in: a Service or namespace labelled `istio.io/use-waypoint: shop-waypoint`, which
the `istio/v1alpha1/mesh` trait's `waypoint` sets for a component.

`for: workload` takes traffic to pods addressed directly instead, and `for: all` both. `revision: canary` runs it from
the canary control plane during a [canary upgrade](/addons/catalog/istio/canary-upgrades).

It is healthy once Istio has it running (the Gateway's Programmed condition), and needs the addon's ambient data plane.
