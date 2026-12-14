## Example

Only the bookshop's web front end may call its API, at most 20 requests a second across every caller:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: books
  namespace: books
spec:
  components:
    - name: api
      type: webservice
      properties:
        image: stefanprodan/podinfo:6.9.2
        ports:
          - port: 9898
            expose: true
      traits:
        - type: linkerd/v1alpha1/mesh
        - type: linkerd/v1alpha1/authorization
          properties:
            ports:
              - port: 9898
                protocol: HTTP/1
                allow:
                  serviceAccounts:
                    - name: web
                rateLimit:
                  total: 20
```

For port 9898 the trait makes a Server `api-9898` selecting the component's pods, which refuses whatever no
authorization lets in; a MeshTLSAuthentication `api-9898-identities` naming `web`'s identity in `books`, and an
AuthorizationPolicy of the same name allowing it; and an HTTPLocalRateLimitPolicy `api-9898`. A call from any other
pod is refused with a 403 (or the connection is closed, for traffic that isn't HTTP), and beyond the limit callers get
429.

The caller must be in the mesh for its service account or namespace to count, as its identity comes from its proxy.
`networks` lets callers in by address instead, meshed or not:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: books
  namespace: books
spec:
  components:
    - name: api
      type: webservice
      properties:
        image: stefanprodan/podinfo:6.9.2
        ports:
          - port: 9898
            expose: true
          - port: 9797
      traits:
        - type: linkerd/v1alpha1/mesh
        - type: linkerd/v1alpha1/authorization
          properties:
            ports:
              - port: 9898
                allow:
                  namespaces: [books]
              - port: 9797
                allow:
                  serviceAccounts:
                    - name: prometheus
                      namespace: monitoring
                  networks: [10.0.0.0/8]
```

A policy's authentications must all match, so the trait gives `networks` an AuthorizationPolicy of its own: on 9797, a
caller from `monitoring/prometheus` or one from `10.0.0.0/8` gets in.

## Paths open to any caller

Some callers can't be in the mesh: a controller checking a pod's health from outside it, say. `openPaths` lets any
caller use the paths listed, meshed or not, from anywhere, while the rest of the port stays with `allow`. These paths
skip identity altogether, so open only what is safe for anyone to call, such as a health check.

KubeRay's operator is one: it checks each Ray Serve proxy at `GET :8000/-/healthz` from outside the mesh, and a
RayService never goes Ready until that answers. A model served on a meshed Ray cluster, which only the Gateway's NGINX
may call, by its mesh identity:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: predict
  namespace: ml
spec:
  components:
    - name: predict
      type: kuberay/v1alpha1/ray-service
      properties:
        applications:
          - name: predict
            importPath: serve_app:app
            routePrefix: /predict
        cluster:
          workerGroups:
            - name: cpu
              replicas: 1
      traits:
        - type: linkerd/v1alpha1/mesh
        - type: linkerd/v1alpha1/authorization
          properties:
            ports:
              - port: 8000
                protocol: HTTP/1
                allow:
                  serviceAccounts:
                    - name: edge-nginx
                      namespace: edge
                openPaths:
                  - path: /-/healthz
```

A Server with routes refuses a request no route matches, so the trait makes two HTTPRoutes on the Server:
`predict-8000-open` for the open paths, which an AuthorizationPolicy of the same name lets anyone call (with a
NetworkAuthentication for `0.0.0.0/0` and `::/0`), and `predict-8000-rest` for everything else, which only `allow` lets
in. A path matches
exactly by default; `match: PathPrefix` opens it and everything under it, by whole segments. The prefix `/` would open
the whole port, so the trait refuses it, as it does a path without a leading `/`, a query, the same path twice, paths on
an `opaque` or `TLS` port, and `openPaths` beside `deny`. A port with `openPaths` and no `allow` takes only the open
paths, from anyone, and refuses the rest.

The Server selects pods by the component label, which the kuberay definitions put on the head and every worker, so it
covers each Serve proxy. Mesh the whole cluster with `linkerd/v1alpha1/mesh`, as above: a pod without a proxy answers
on the port with no Server to stop anyone.

## Ports with no entry

A port the trait doesn't list takes the mesh's default inbound policy: the addon's `defaultInboundPolicy`, or the
`mesh` trait's for these pods. With the default, `all-unauthenticated`, an unlisted port takes anything.

## What its status says

Servers and authorizations report no status, so the message says who the trait lets in. A rate limit does: Linkerd
writes an `Accepted` condition on it, and one it refuses turns the trait unhealthy with Linkerd's reason. With the
linkerd CLI and Linkerd Viz, `linkerd viz authz -n books deploy/api` shows the traffic each authorization let in or
refused.
