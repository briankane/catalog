## Example

STRICT mutual TLS for every workload in `shop`, so nothing outside the mesh can reach them, except the web front end's
port 9898, which a load balancer outside the mesh calls in plaintext:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-mtls
  namespace: shop
spec:
  components:
    - name: shop-mtls
      type: istio/v1alpha1/peer-authentication
    - name: web-mtls
      type: istio/v1alpha1/peer-authentication
      properties:
        selector:
          app.oam.dev/component: web
        mode: STRICT
        ports:
          - port: 9898
            mode: PERMISSIVE
```

A PeerAuthentication with no selector covers the namespace; one with a selector covers those pods and wins over the
namespace's. A port's own mode needs a selector, as Istio applies it only to the pods it picks. For the whole mesh at
once, enable the addon with `meshMTLS=strict` instead.

The component is healthy unless Istio's analysis reports an error on it, such as a selector matching nothing; its
status names what Istio found.
