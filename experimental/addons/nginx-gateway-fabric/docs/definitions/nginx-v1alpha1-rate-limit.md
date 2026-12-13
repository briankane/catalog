## Example

The shop's route takes 10 requests a second from each client, with bursts of 20 served at once; past that a client
gets 429 until it slows down:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: shop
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
            rules:
              - path: /
                port: 9898
        - type: nginx/v1alpha1/rate-limit
          properties:
            rate: 10r/s
            burst: 20
            noDelay: true
            rejectCode: 429
```

The RateLimitPolicy takes the component's name and targets the HTTPRoute `gateway-api/v1alpha1/http-route` makes for
the same component, which also takes its name. On a `gateway-api/v1alpha1/grpc-route`, set `routeKind: GRPCRoute`.

## From ingress-nginx

| ingress-nginx annotation | rate-limit |
| --- | --- |
| `nginx.ingress.kubernetes.io/limit-rps: "10"` | `rate: 10r/s`, `burst: 50`, `noDelay: true` |
| `nginx.ingress.kubernetes.io/limit-rpm: "600"` | `rate: 600r/m`, `burst: 3000`, `noDelay: true` |
| `nginx.ingress.kubernetes.io/limit-burst-multiplier: "3"` | `burst` as the rate times the multiplier: `30` for `10r/s` |

ingress-nginx always let a client burst, to five times the rate unless `limit-burst-multiplier` said otherwise, and
served the burst at once, so its limits map to a `burst` and `noDelay: true`. With no `burst`, a client gets one
request per tick of the rate and the next one inside it is refused. ingress-nginx refused with 503, as NGINX does;
`rejectCode: 429` is the clearer answer for an API. The
limit is per NGINX pod: with `proxyReplicas` of 2, a client spread over both gets twice the rate.

## Health

The trait is healthy once NGINX Gateway Fabric has accepted the policy on each Gateway the route is attached to. Until
the route is on a Gateway of the addon's class, nothing reports on the policy, and the trait waits, saying so. On a
Gateway another implementation runs, it waits for good: only NGINX Gateway Fabric reads it.
