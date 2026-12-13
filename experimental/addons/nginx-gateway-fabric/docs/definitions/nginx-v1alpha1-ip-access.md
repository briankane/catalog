## Example

Only the office's addresses reach the admin app; everyone else gets 403:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: admin
  namespace: shop
spec:
  components:
    - name: admin
      type: webservice
      properties:
        image: stefanprodan/podinfo:6.9.2
        ports:
          - port: 9898
            expose: true
      traits:
        - type: gateway-api/v1alpha1/http-route
          properties:
            gateway: edge
            gatewayNamespace: gateway-infra
            hostnames:
              - admin.example.com
            rules:
              - path: /
                port: 9898
        - type: nginx/v1alpha1/ip-access
          properties:
            allow:
              - 198.51.100.0/24
              - 203.0.113.7
```

`deny` in place of `allow` keeps the listed addresses out and lets everyone else in. One trait does one or the other.

## The client's address

NGINX checks the address the connection comes from. Behind a cloud load balancer that is the client's only when the
Gateway's Service keeps it: the addon's NGINX Services set `externalTrafficPolicy: Local`, which most load balancers
honour. Behind a proxy that rewrites it, such as a CDN, the address is the proxy's, so list the proxy's ranges or set
the real client address in the NGINX config through the `values` override (`nginx.config.rewriteClientIP`).

## From ingress-nginx

`nginx.ingress.kubernetes.io/whitelist-source-range: 198.51.100.0/24,203.0.113.7` becomes `allow` with the same
entries, one per line; `denylist-source-range` becomes `deny`.
