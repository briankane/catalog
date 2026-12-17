---
title: Preview environments
---

A preview environment per pull request is one Application: a virtual cluster, and the app deployed into it. CI
applies it when the pull request opens, applies it again on each push, and deletes it when the pull request closes,
which takes the virtual cluster and everything in it away together.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-pr-123
  namespace: vela-system
  labels: {previews.acme.dev/pr: "123"}
spec:
  components:
    - name: pr-123
      type: vcluster/v1alpha1/vcluster
      properties:
        persistence: {enabled: false}
        namespaces: [shop]
        cluster:
          name: shop-pr-123
          labels: {purpose: preview}
    - name: shop-api
      type: webservice
      properties:
        image: ghcr.io/acme/shop-api:pr-123
        ports: [{port: 8080, expose: true}]
    - name: shop-web
      type: webservice
      properties:
        image: ghcr.io/acme/shop-web:pr-123
        ports: [{port: 80, expose: true}]
  policies:
    - name: hub
      type: topology
      properties: {clusters: [local]}
    - name: preview
      type: topology
      properties: {clusters: [shop-pr-123], namespace: shop}
    - name: the-cluster
      type: override
      properties: {selector: [pr-123]}
    - name: the-app
      type: override
      properties: {selector: [shop-api, shop-web]}
  workflow:
    steps:
      - name: create-cluster
        type: deploy
        properties: {policies: [hub, the-cluster]}
      - name: deploy-app
        type: deploy
        properties: {policies: [preview, the-app]}
```

What each part does:

- **Two deploy steps.** The first makes the virtual cluster on the hub, and finishes only once it's ready and
  registered. The second deploys the app into it, by the name `shop-pr-123` the first step gave it. The step order is
  what makes the app wait: don't add `dependsOn` from the app's components to `pr-123`, since a deploy step waits for
  a dependency only among the components it deploys itself, and the second step would wait for good.
- **The overrides** pick which components each step deploys. Without them, each step would deploy every component
  to its clusters.
- **`persistence.enabled: false`** keeps the virtual cluster's state in memory. A preview needs nothing kept: if the
  pod restarts, the virtual cluster starts empty, the addon registers its new token within about a minute, and
  KubeVela puts the app back at its next reconcile.
- **`namespaces: [shop]`** makes the namespace the app deploys into, inside the virtual cluster, as it starts.
- **`vela-system`.** Registering a cluster writes into `vela-system`, which KubeVela 1.12 keeps for Applications
  there. A CI pipeline that may only create Applications in its own namespace can still make an unregistered virtual
  cluster (`register: false`) and deploy into it with `vcluster connect` and its own tools.

The first deploy takes about a minute on a warm cluster: most of it is the virtual cluster's API server starting.

## From CI

Apply the Application with the pull request's number and image tags filled in, and wait for it:

```shell
vela up -f preview.yaml --wait --timeout 10m
```

When the pull request closes:

```shell
vela delete shop-pr-123 -n vela-system --yes
```

Deleting removes the cluster Secret first, then the virtual cluster with the app inside it. KubeVela treats a cluster
that's no longer registered as gone, so nothing waits on the app's own objects. The namespace
`vcluster-pr-123` stays behind, empty: Helm made it, and KubeVela leaves what it didn't make. Clean these up from
time to time, or have CI delete it after the Application:

```shell
kubectl delete namespace vcluster-pr-123
```

Every preview carries the `previews.acme.dev/pr` label, so a sweep for previews whose pull request has closed is a
label query: `kubectl get applications.core.oam.dev -n vela-system -l previews.acme.dev/pr`.
