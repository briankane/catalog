---
title: NGINX Gateway Fabric
---

The nginx-gateway-fabric addon installs [NGINX Gateway Fabric](https://github.com/nginx/nginx-gateway-fabric), which
runs NGINX as an implementation of the Kubernetes [Gateway API](https://gateway-api.sigs.k8s.io): a Gateway names the
ports traffic comes in on, and HTTPRoutes send it on to Services by host name and path. It's the way onto the Gateway
API for anyone who ran ingress-nginx, which is retired: the same NGINX underneath, and the annotations people relied
on (rate limits, IP allow lists, body size and timeouts, basic auth) carried across as definitions.

The Gateway API's CRDs, and the definitions for Gateways and routes, come from the
[gateway-api addon](/addons/catalog/gateway-api/), which this one depends on: `gateway-api/v1alpha1/gateway`, with its
`gatewayClassName` set to `nginx`, and `gateway-api/v1alpha1/http-route` and its sibling routes. This addon ships only
what is NGINX Gateway Fabric's own, as the `nginx` crate:

| Definition | Type | What it does |
| --- | --- | --- |
| `nginx/v1alpha1/rate-limit` | Trait | Limits the requests each client sends through the component's route |
| `nginx/v1alpha1/ip-access` | Trait | Lets only listed addresses through the route, or keeps them out |
| `nginx/v1alpha1/route-settings` | Trait | Request body size and timeout, and the timeouts and buffering towards the component |
| `nginx/v1alpha1/authentication` | Component | Basic or API key authentication, which a route's rule names |

Each has its own reference page, linked from the [addon's overview](/addons/catalog/nginx-gateway-fabric/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable nginx-gateway-fabric
```

This enables the gateway-api addon first, where it isn't enabled yet, for the Gateway API CRDs, then installs NGINX
Gateway Fabric `2.9.2`, from the project's chart in its OCI registry, `oci://ghcr.io/nginx/charts`, into
`nginx-gateway`, on every cluster, or the ones `clusters` names. The chart makes the `nginx` GatewayClass
(`gatewayClass` names it otherwise). Check it is running:

```shell
vela status addon-nginx-gateway-fabric -n vela-system
```

The addon is healthy once the control plane is up and has accepted the GatewayClass. The addon needs KubeVela 1.12 or
later, and Kubernetes 1.33 or later (NGINX Gateway Fabric itself supports 1.32 on).

### Where NGINX runs

The addon installs the control plane alone. Each Gateway of the `nginx` class gets its own NGINX: a Deployment and a
Service, named after the Gateway, in the Gateway's namespace, which the control plane makes when the Gateway appears
and deletes with it. `proxyReplicas`, `serviceType` and `proxyResources` set them for every Gateway of the class; the
placement parameters (`nodeSelector`, `tolerations`, `affinity`) reach both the control plane and every Gateway's NGINX,
so edge nodes take both. `serviceType` is `LoadBalancer` by default, which needs a cloud's load balancer, or the
[metallb addon](/addons/catalog/metallb/) on bare metal. Cloud load balancer annotations for one Gateway go on
`gateway-api/v1alpha1/gateway`'s `infrastructure.annotations`.

### CRDs

NGINX Gateway Fabric needs its own CRDs (NginxProxy, the policies and filters) and the Gateway API's. Before the chart,
on each cluster, a Job of the addon's applies NGINX Gateway Fabric's server-side from `deploy/crds.yaml` at the release
that `version` names, and every installer then installs the chart without CRDs of its own. The Gateway API's CRDs are
the gateway-api addon's; its Application is enabled first but not waited on, so the Job then waits, up to 5 minutes,
for Gateway API CRDs of 1.0 or later.

So the CRDs upgrade with the addon: a new `version` is a new Job, which applies that release's CRDs before the chart
moves on. `version` is exact on every installer, since the CRDs come from one release, and at `2.9.0` or later. Going
back to an older version is refused.

The Job first checks for NGINX Gateway Fabric 1.x, whose NginxProxy and ObservabilityPolicy were stored at
`v1alpha1`, a version 2.x no longer serves. It refuses those, pointing at
[upstream's 1.x to 2.x guide](https://docs.nginx.com/nginx-gateway-fabric/install/upgrade-version/#upgrade-from-v1x-to-v2x),
which is a fresh install. While the Job fails, the addon shows it as not healthy and retries; its log says why:

```shell
kubectl -n vela-system get jobs | grep nginx-gateway-fabric-crds
kubectl -n vela-system logs job/<that job>
```

The Job downloads from `raw.githubusercontent.com`, so each cluster needs to reach it. Where it can't, put a mirror of
the file behind `crdsURL`, laid out as `<crdsURL>/v<version>/deploy/crds.yaml`. The Job runs `alpine/k8s` (kubectl,
curl and yq), pinned by digest, as a non-root user with a ServiceAccount that may only read and write
CustomResourceDefinitions.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later; `installWith=argo`
writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the experimental registry, and
the addon enables either dependency when it is missing; an older one already enabled is refused. The CRDs come from the
Job, as above, whichever installer.

```shell
vela addon enable nginx-gateway-fabric installWith=flux
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/nginx-gateway-fabric/parameters) page.
For a chart setting with no parameter, the hidden `values` parameter passes chart values as they are, over what the
parameters set; the chart's settings are in its
[values.yaml for 2.9.2](https://github.com/nginx/nginx-gateway-fabric/blob/v2.9.2/charts/nginx-gateway-fabric/values.yaml).
Nothing checks them, so use it at your own risk.

```shell
vela addon upgrade nginx-gateway-fabric 'values.nginx.service.type=NodePort'
```

`replicas` scales the control plane, of which one leads at a time; `highAvailability` adds a PodDisruptionBudget over
it and over each Gateway's NGINX, and needs `replicas` and `proxyReplicas` of 2 or more. `monitoring` makes
ServiceMonitors for both, and needs the Prometheus operator's CRDs, such as from the
[prometheus addon](/addons/catalog/prometheus/).

Already running NGINX Gateway Fabric, from a `helm install`, your own Argo CD Application or a Flux HelmRelease?
[Already running nginx-gateway-fabric?](/addons/catalog/nginx-gateway-fabric/already-running) has what the addon does
with it, what it refuses, and how to hand it over. Upstream's own Helm install names its release `ngf`, so
`releaseName=ngf` takes it over in place.

Keep the release name once Gateways exist. The control plane labels each Gateway's NGINX with it, and a Deployment's
selector can't change, so under another name each Gateway's Service selects nothing until its NGINX Deployment is
deleted, and the control plane makes it again: `kubectl -n <namespace> delete deployment <gateway>-nginx`.

### What the addon leaves off

- **F5's product telemetry.** NGINX Gateway Fabric reports to F5 once a day by default: the cluster's UID, its node
  count and Kubernetes version, and counts of Gateway API and NGINX Gateway Fabric resources. The addon turns that off;
  `productTelemetry=true` turns it back on.
- **Snippets.** SnippetsFilter and SnippetsPolicy let anyone who can write one put raw NGINX configuration into a
  shared proxy, the kind of hole ingress-nginx's `configuration-snippet` was. They stay off, as the chart has them.
  `values.nginxGateway.snippets.enable=true` turns them on, for a cluster where only the platform team can write them.
- **The Gateway API's experimental kinds.** The chart serves the standard channel. For experimental ones, enable the
  gateway-api addon with `crds=experimental` and set `values.nginxGateway.gwAPIExperimentalFeatures.enable=true`.

## A Gateway, and routes to it

A platform team makes the Gateway once, here in `gateway-infra`, taking routes from every namespace:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: edge
  namespace: gateway-infra
spec:
  components:
    - name: edge
      type: gateway-api/v1alpha1/gateway
      properties:
        gatewayClassName: nginx
        listeners:
          - name: http
            port: 80
            protocol: HTTP
            allowedNamespaces: All
```

NGINX Gateway Fabric gives it an NGINX of its own in `gateway-infra`, and the Gateway's status carries the address its
Service gets. An app then routes to it with `gateway-api/v1alpha1/http-route`, and adds what NGINX does on top with
this addon's definitions. Here the shop asks for a password from the `shop-users` Secret, limits each client to 10
requests a second with bursts of 20, and takes uploads of up to 10 MB:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: shop-users
      type: nginx/v1alpha1/authentication
      properties:
        basic:
          secret: shop-users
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
            hostnames:
              - shop.example.com
            rules:
              - path: /
                port: 9898
                extensionRefs:
                  - group: gateway.nginx.org
                    kind: AuthenticationFilter
                    name: shop-users
        - type: nginx/v1alpha1/rate-limit
          properties:
            rate: 10r/s
            burst: 20
            rejectCode: 429
        - type: nginx/v1alpha1/route-settings
          properties:
            maxBodySize: 10m
```

The traits target the HTTPRoute `http-route` makes for the same component, which takes the component's name, so they
belong on the component that carries the route. Each is healthy once NGINX Gateway Fabric has accepted its policy, and
waits until the route is attached to one of its Gateways, saying so. On a Gateway of another class, such as Envoy
Gateway's, they wait for good: only NGINX Gateway Fabric reads them.

## Moving from ingress-nginx

[Moving from ingress-nginx](/addons/catalog/nginx-gateway-fabric/from-ingress-nginx) runs the two side by side, app by
app, and maps the core `gateway` trait and ingress-nginx's annotations onto Gateway API routes and this addon's
definitions.

## Beside other Gateway API implementations

Each implementation runs only the Gateways of its own class, so NGINX Gateway Fabric (`nginx`), the envoy-gateway addon
(`envoy-gateway`), traefik (`traefik`) and istio (`istio`) can share a cluster; an app picks one by the Gateway it
attaches to. None of them installs the Gateway API's CRDs, which are the gateway-api addon's alone. Each Gateway gets a
LoadBalancer Service of its own, so on a cloud each has an address; on k3s's servicelb, two LoadBalancers on the same
port leave the second pending.

| Pick | When |
| --- | --- |
| nginx-gateway-fabric | An NGINX shop, or moving off ingress-nginx while keeping NGINX's behaviour: rate limits, body sizes, timeouts and basic auth Secrets carry across |
| envoy-gateway | The widest policy set: OIDC, external auth (oauth2-proxy's `sign-in` builds on it), and Agent Router for AI traffic |
| traefik | Staying on the Ingress API for now: its `ingressNginx` setting serves class `nginx` Ingresses, annotations and all |

oauth2-proxy's `sign-in` trait is an Envoy Gateway SecurityPolicy, so it does nothing on an NGINX Gateway Fabric
Gateway; use `nginx/v1alpha1/authentication`, or put that app behind Envoy Gateway.

## Disabling

```shell
vela addon disable nginx-gateway-fabric
```

It refuses while an Application uses one of the `nginx` definitions, naming them, so take those off first.

This uninstalls the control plane and the `nginx` GatewayClass. It never deletes the CRDs, whichever installer, so
every NGINX Gateway Fabric policy and filter stays in place, and so does every Gateway and route, which are
gateway-api's. Each Gateway's NGINX Deployment and Service belong to its Gateway, so they stay while it does, still
serving the last configuration they had, with no control plane to update them.

It also leaves what the chart's certificate Job makes at install, which no uninstall deletes: the `server-tls` and
`agent-tls` Secrets in `nginx-gateway`, and so the namespace. Enabled again under the same release name, the addon
uses them as they are. Their certificate names the release's Service, though, and the chart never replaces them, so
clear them before enabling under another `releaseName`, or each Gateway's NGINX can't reach the control plane. Once
nothing else of yours is in the namespace, clear it on each cluster the addon ran on, and the CRDs if you are done
with NGINX Gateway Fabric for good, as upstream's uninstall does:

```shell
kubectl delete namespace nginx-gateway
kubectl delete -f https://raw.githubusercontent.com/nginx/nginx-gateway-fabric/v2.9.2/deploy/crds.yaml
```
