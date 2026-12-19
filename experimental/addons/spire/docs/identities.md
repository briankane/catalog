---
title: Identities
---

A SPIFFE ID names a workload: `spiffe://<trust domain>/<path>`. The server issues one to each pod a ClusterSPIFFEID
selects, and the spire addon offers two ways to write them.

## The default identity

Pods the `workload-api` trait marks get `spiffe://<trust domain>/ns/<namespace>/sa/<service account>`, from the
chart's default ClusterSPIFFEID. Nothing else is needed, and since the ID follows from where the pod runs, any team can
use the trait in its own namespace. Peers authorise on it: a payments service accepting calls only from
`spiffe://prod.example.com/ns/orders/sa/checkout`.

## A named identity

A `spiffe-id` component names an identity of its own for pods that ask for it. The pods' trait names it with
`identity`, and the component selects them by that:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: identities
  namespace: vela-system
spec:
  components:
    - name: payments-api
      type: spire/v1alpha1/spiffe-id
      properties:
        path: /payments/api
        namespaces: [payments]
        identity: payments-api
        dnsNames: [api.payments.svc]
```

```yaml
      traits:
        - type: spire/v1alpha1/workload-api
          properties:
            identity: payments-api
```

The pods in `payments` whose trait says `identity: payments-api` get `spiffe://prod.example.com/payments/api`, with
`api.payments.svc` in their certificate, as well as their default identity. `podLabels` selects pods by their labels
instead, or as well.

A ClusterSPIFFEID can give any pod in any namespace it names any identity, so `spiffe-id` is refused outside
`vela-system`. The path is a literal: no templates, no `..`, and the trust domain is always the server's.

The component is healthy once SPIRE's controller-manager has written an entry for every pod it selects, and its status
counts them: `2 pods selected, 2 entries`. Where another ClusterSPIFFEID names the same pods, its message says how many
entries were masked.

## Lifetimes

`ttl` and `jwtTtl` on a `spiffe-id` set its SVIDs' lifetimes; otherwise the addon's `ttl.x509` and `ttl.jwt` apply.
