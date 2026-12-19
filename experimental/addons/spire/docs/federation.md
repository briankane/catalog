---
title: Federation
---

Each SPIRE server is its own trust domain. Federation lets workloads in one trust domain verify workloads in another:
each server fetches the other's trust bundle, its public CA certificates and JWT keys, from the other's bundle endpoint,
and keeps it current as the CA rotates. Only public bundles cross; no key leaves its server.

With the addon on several clusters, each cluster is its own trust domain, so federation is how their workloads trust
each other.

## Open the bundle endpoint

Each side serves its bundle on the server's bundle endpoint:

```shell
vela addon enable spire trustDomain=eu.example.com federation.enabled=true
```

It listens on 8443 on the `spire-server` Service in `spire-server`, a ClusterIP. The other trust domain's server must
reach it, so expose it the way your clusters reach each other: a LoadBalancer Service, or an Ingress that passes TLS
through. With an Ingress that ends TLS on a web certificate, use the `httpsWeb` profile below.

## Trust the other side

A `federation` component, on each side, names the other trust domain and its endpoint:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: federation
  namespace: vela-system
spec:
  components:
    - name: us
      type: spire/v1alpha1/federation
      properties:
        trustDomain: us.example.com
        bundleEndpointURL: https://spire-bundle.us.example.com:8443
        profile:
          httpsSpiffe:
            endpointSPIFFEID: spiffe://us.example.com/spire/server
        bundle: |
          {"keys": [ ... ]}
```

With `httpsSpiffe`, the default and SPIRE's own, the endpoint proves its SPIFFE ID with a certificate from the other
trust domain, so the server needs that trust domain's bundle once to check it: `bundle` gives it, as the other side
prints it.

```shell
kubectl -n spire-server exec statefulset/spire-server -c spire-server -- \
  /opt/spire/bin/spire-server bundle show -format spiffe
```

After that first fetch the server keeps it current itself. With `httpsWeb`, the endpoint has a certificate from a CA
the server already trusts, and no bundle is needed.

`federation` is refused outside `vela-system`: a trusted trust domain is trusted by the whole cluster. Its status says
what the server was told; `spire-server federation list` and `bundle list` on the server show what it fetched.

## Let workloads use it

A workload gets the other trust domain's bundle only when its identity federates with it, through a `spiffe-id`
component's `federatesWith`:

```yaml
    - name: payments-api
      type: spire/v1alpha1/spiffe-id
      properties:
        path: /payments/api
        namespaces: [payments]
        identity: payments-api
        federatesWith: [us.example.com]
```

The pods then verify peers from `us.example.com` too, and can authorise them by their SPIFFE IDs.
