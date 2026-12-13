# NGINX Gateway Fabric (experimental)

Installs [NGINX Gateway Fabric](https://github.com/nginx/nginx-gateway-fabric), NGINX as a Kubernetes Gateway API
implementation, on every cluster, or the ones `clusters` names. The Gateway API's CRDs and the definitions for Gateways
and routes come from the gateway-api addon, which it depends on; this addon makes the `nginx` GatewayClass and gives
Applications the NGINX features ingress-nginx's annotations used to carry, as the `nginx` crate.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable nginx-gateway-fabric                      # NGINX Gateway Fabric 2.9.2
vela addon enable nginx-gateway-fabric installWith=flux     # through a Flux HelmRelease
```

| Definition | Type | What it does |
| --- | --- | --- |
| `nginx/v1alpha1/rate-limit` | Trait | Limits the requests each client sends through the component's route |
| `nginx/v1alpha1/ip-access` | Trait | Lets only listed addresses through the route, or keeps them out |
| `nginx/v1alpha1/route-settings` | Trait | Request body size and timeout, and the timeouts and buffering towards the component |
| `nginx/v1alpha1/authentication` | Component | Basic or API key authentication, which a route's rule names in `extensionRefs` |

The traits target the HTTPRoute that the gateway-api addon's `http-route` makes for the same component.

The way off ingress-nginx, which is retired: the two run side by side while apps move one at a time, and the
ingress-nginx addon is left as it is. See [docs/from-ingress-nginx.md](docs/from-ingress-nginx.md).

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `version` is an exact NGINX Gateway Fabric release, at
`2.9.0` or later; going back to an older one is refused. A Job applies the release's CRDs before the chart, so each
cluster needs to reach `raw.githubusercontent.com`, or a mirror named in `crdsURL`. F5's product telemetry is off
unless `productTelemetry=true`. Disabling the addon leaves the CRDs, every policy and filter in them, and each
Gateway's NGINX while its Gateway stays.

## Tests

```shell
vela def test experimental/addons/nginx-gateway-fabric
```
