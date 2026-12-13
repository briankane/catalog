## Example

The shop asks for a user and password from the `shop-users` Secret. The component makes the AuthenticationFilter; the
route's rule names it in `extensionRefs`:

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
          realm: Shop staff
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
                extensionRefs:
                  - group: gateway.nginx.org
                    kind: AuthenticationFilter
                    name: shop-users
```

## The Secret

The definition names the Secret and never holds a password: KubeVela keeps what an Application applies, so users and
keys stay out of it. Make the Secret in the Application's namespace, with the users under the key `auth`, as htpasswd
writes them:

```shell
htpasswd -c htpasswd alice
kubectl -n shop create secret generic shop-users --from-file=auth=htpasswd
```

That is ingress-nginx's format too, so a Secret an Ingress's `auth-secret` named works as it is, once it is in the
route's namespace.

For API keys, the `auth` key holds one `client-name:api-key` pair per line, and requests carry the key in the
`X-API-Key` header unless `sources` says otherwise:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: catalog-api
  namespace: shop
spec:
  components:
    - name: catalog-keys
      type: nginx/v1alpha1/authentication
      properties:
        apiKey:
          secret: catalog-keys
          sources:
            - type: Header
              name: X-API-Key
            - type: Query
              name: api_key
```

```shell
printf 'web-frontend:%s\n' "$(openssl rand -hex 24)" >keys
kubectl -n shop create secret generic catalog-keys --from-file=auth=keys
```

JWT and OIDC filters need NGINX Plus, so the definition leaves them out.

## Health

The component is healthy as soon as the filter is applied, and its message says how to name it from a route. It turns
unhealthy only when NGINX Gateway Fabric refuses it, such as for a missing Secret, with NGINX Gateway Fabric's message.
A route naming a filter that NGINX Gateway Fabric doesn't know shows on the route's own status, as `ResolvedRefs`.

## From ingress-nginx

`nginx.ingress.kubernetes.io/auth-type: basic`, `auth-secret: shop-users` and `auth-realm` become this component with
`basic.secret` and `basic.realm`, named from the route's `extensionRefs`.
