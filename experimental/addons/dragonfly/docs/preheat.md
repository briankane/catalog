---
title: Preheating
---

A node pulling an image no peer holds yet fetches it from the registry, through a seed peer, so the first pod on the
first node starts no faster than without Dragonfly. Preheating moves that first fetch earlier: the manager has the
seed peers, or every node, fetch an image or file before anything needs it. It needs managed mode.

Both definitions run a Job in the Application's namespace, from a pinned `alpine/k8s` image, that posts a preheat job
to the manager's open API, `/oapi/v1/jobs`, and polls it until it succeeds or fails. The Job signs in with the token in
the Secret `dragonfly-preheat`, which the addon generates in `vela-system`; it reads it by reference, so the token is
never in the Application. Two things let it reach the manager:

- the Secret `dragonfly-preheat` in the Application's namespace: an Application in `vela-system` has it, and one
  elsewhere needs a copy, which is what lets a namespace preheat;
- in a namespace other than `vela-system`, the label `dragonfly.oam.dev/preheat: "true"` on the namespace, which the
  NetworkPolicy in front of the manager allows.

```shell
kubectl label namespace shop dragonfly.oam.dev/preheat=true
kubectl -n vela-system get secret dragonfly-preheat -o json \
  | jq '{apiVersion, kind, type, data, metadata: {name: .metadata.name, namespace: "shop"}}' | kubectl apply -f -
```

The token can preheat, and do anything else the open API offers, so give it to the namespaces you trust with that.

## Scope

| `scope` | Which peers fetch |
| --- | --- |
| `all-seed-peers` (the default) | every seed peer, which every node then fetches from |
| `single-seed-peer` | one seed peer |
| `all-peers` | every node's client, so each node has the image before a pod is scheduled there |

## The step

The `preheat` step preheats images, as pods name them, and files, by URL, and waits until they are there:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: vela-system
spec:
  components:
    - name: api
      type: webservice
      properties:
        image: ghcr.io/acme/shop-api:2.3.0
  workflow:
    steps:
      - name: preheat
        type: dragonfly/v1alpha1/preheat
        properties:
          images:
            - ghcr.io/acme/shop-api:2.3.0
          scope: all-peers
      - name: deploy
        type: deploy
```

A file's query parameters that change on every request, such as a presigned URL's signature, go in
`filteredQueryParams`, so the peers see one file rather than a new one each time.

## The trait

The `preheat-images` trait preheats every image a component's pods use, init containers too, before KubeVela applies
the component, so the component waits on the preheat rather than its pods on the registry:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: vela-system
spec:
  components:
    - name: api
      type: webservice
      properties:
        image: ghcr.io/acme/shop-api:2.3.0
      traits:
        - type: dragonfly/v1alpha1/preheat-images
```

Its Job is named for what it preheats, so a new image is a new Job; the old one goes with the old revision.

## Private images

The step and trait take no registry credentials: a private image's layers come to the seed peers when the first node
pulls it, with the credentials its pod sends. The peers then serve those layers to other nodes, whatever credentials
their pods have: see [what a peer serves](/addons/catalog/dragonfly/nodes#which-registries).
