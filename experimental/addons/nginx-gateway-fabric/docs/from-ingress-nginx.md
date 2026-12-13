---
title: Moving from ingress-nginx
---

ingress-nginx is retired: the Kubernetes project stopped maintaining it in March 2026, so it gets no more fixes,
security ones included. The catalog's ingress-nginx addon still enables, and still runs a much older release, so it
keeps working until you move. NGINX Gateway Fabric is the closest way across: the same NGINX underneath, on the
Gateway API in place of the Ingress API, with this addon's definitions for the annotations that have no Gateway API
field.

There is no takeover. They are two addons serving two APIs, so the move runs side by side, app by app, and nothing is
switched off until you switch it off. Both addons can stay enabled for as long as the move takes.

## 1. Enable NGINX Gateway Fabric beside ingress-nginx

```shell
vela addon enable nginx-gateway-fabric
```

The ingress-nginx addon's Service is a ClusterIP by default, so nothing clashes; with `serviceType=LoadBalancer` the two
get addresses of their own. The `nginx` GatewayClass this addon makes and ingress-nginx's `nginx` IngressClass share a
name, but they are different kinds, and neither controller reads the other's.

## 2. A Gateway for the apps to move onto

A platform Application with a Gateway of class `nginx`, taking routes from every namespace, as the guide's
[A Gateway, and routes to it](/addons/catalog/nginx-gateway-fabric/guide#a-gateway-and-routes-to-it) shows. For HTTPS,
add an HTTPS listener with the certificate Secret the Ingresses used in `tls.secret`; a Secret in another namespace
needs a `gateway-api/v1alpha1/reference-grant` there.

## 3. Move each app

Here is an app as it runs on ingress-nginx today, through KubeVela's built-in `gateway` trait, with a rate limit and
basic auth from annotations:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: legacy
  namespace: shop
spec:
  components:
    - name: legacy
      type: webservice
      properties:
        image: stefanprodan/podinfo:6.9.2
        ports:
          - port: 9898
            expose: true
      traits:
        - type: gateway
          properties:
            domain: legacy.example.com
            http:
              /: 9898
            annotations:
              nginx.ingress.kubernetes.io/limit-rps: "5"
              nginx.ingress.kubernetes.io/auth-type: basic
              nginx.ingress.kubernetes.io/auth-secret: shop-users
              nginx.ingress.kubernetes.io/auth-realm: Shop staff
```

Add the route and the definitions beside the `gateway` trait. The Ingress and the HTTPRoute both serve, each through
its own NGINX, so you can check the new address before anyone is sent to it. The `shop-users` Secret is used as it is:
both read htpasswd lines under the key `auth`. ingress-nginx let a client burst to five times `limit-rps` and served
the burst at once, so the rate limit says the same with `burst` and `noDelay`; without them, a second request inside
the same fifth of a second is refused.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: legacy
  namespace: shop
spec:
  components:
    - name: legacy-users
      type: nginx/v1alpha1/authentication
      properties:
        basic:
          secret: shop-users
          realm: Shop staff
    - name: legacy
      type: webservice
      properties:
        image: stefanprodan/podinfo:6.9.2
        ports:
          - port: 9898
            expose: true
      traits:
        - type: gateway
          properties:
            domain: legacy.example.com
            http:
              /: 9898
            annotations:
              nginx.ingress.kubernetes.io/limit-rps: "5"
              nginx.ingress.kubernetes.io/auth-type: basic
              nginx.ingress.kubernetes.io/auth-secret: shop-users
              nginx.ingress.kubernetes.io/auth-realm: Shop staff
        - type: gateway-api/v1alpha1/http-route
          properties:
            gateway: edge
            gatewayNamespace: gateway-infra
            hostnames:
              - legacy.example.com
            rules:
              - path: /
                port: 9898
                extensionRefs:
                  - group: gateway.nginx.org
                    kind: AuthenticationFilter
                    name: legacy-users
        - type: nginx/v1alpha1/rate-limit
          properties:
            rate: 5r/s
            burst: 25
            noDelay: true
```

Once the HTTPRoute answers as the Ingress did, point the host name's DNS at the Gateway's address (its status shows it,
`kubectl -n gateway-infra get gateway edge`), let the old records expire, and take the `gateway` trait off. The Ingress
goes with it.

For hand-written Ingresses, [ingress2gateway](https://github.com/kubernetes-sigs/ingress2gateway) converts them with
`ingress2gateway print --providers=ingress-nginx`, rewrites, redirects, canary weights and timeouts included, and
warns about what it can't. Its output is plain Gateway API YAML; this addon's definitions cover the annotations it
leaves behind.

## 4. Disable ingress-nginx

When no Ingress of class `nginx` is left:

```shell
kubectl get ingress -A
vela addon disable ingress-nginx
```

Disabling it touches nothing of NGINX Gateway Fabric's.

## The built-in gateway trait, mapped

| `gateway` trait | Becomes |
| --- | --- |
| `domain` | `http-route`'s `hostnames: [<domain>]` |
| `http: {"/path": port}` | `http-route`'s `rules: [{path, port}]`. Paths match by prefix, which is how NGINX read `ImplementationSpecific` |
| `class` | the Gateway's `gatewayClassName: nginx` |
| `secretName` | an HTTPS listener on the Gateway, with that Secret in `tls.secret` |
| `annotations` | the table below |
| `existingServiceName` | the rule's `service` |
| `name`, several gateways on a component | one `http-route` with several rules |
| `gatewayHost` | the Gateway's address, in its status |

## ingress-nginx's annotations, mapped

| `nginx.ingress.kubernetes.io/...` | Becomes |
| --- | --- |
| `rewrite-target`, `app-root`, `permanent-redirect`, `ssl-redirect`, `upstream-vhost` | `http-route`'s `rewritePath`, `redirect`, `requestHeaders` and `filters` |
| `canary`, `canary-weight` | `http-route`'s `backends` with a `weight` each |
| `limit-rps`, `limit-rpm`, `limit-burst-multiplier` | [`nginx/v1alpha1/rate-limit`](/addons/catalog/nginx-gateway-fabric/definitions/nginx-v1alpha1-rate-limit) |
| `whitelist-source-range`, `denylist-source-range` | [`nginx/v1alpha1/ip-access`](/addons/catalog/nginx-gateway-fabric/definitions/nginx-v1alpha1-ip-access) |
| `proxy-body-size`, `client-body-buffer-size`, `proxy-connect-timeout`, `proxy-read-timeout`, `proxy-send-timeout`, `proxy-buffering` | [`nginx/v1alpha1/route-settings`](/addons/catalog/nginx-gateway-fabric/definitions/nginx-v1alpha1-route-settings) |
| `auth-type: basic`, `auth-secret`, `auth-realm` | [`nginx/v1alpha1/authentication`](/addons/catalog/nginx-gateway-fabric/definitions/nginx-v1alpha1-authentication) |
| `configuration-snippet`, `server-snippet` | Nothing, by design: see [What the addon leaves off](/addons/catalog/nginx-gateway-fabric/guide#what-the-addon-leaves-off) |
| `auth-url`, `enable-cors` | Nothing in NGINX Gateway Fabric's open source edition. For external auth, put the app behind the envoy-gateway addon, whose policies have it |
