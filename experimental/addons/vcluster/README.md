# vcluster

[vCluster](https://vcluster.com) runs a virtual Kubernetes cluster as one pod in a namespace of a host cluster. This
addon makes one a KubeVela component, registered with KubeVela as a cluster of its own, so Applications can deploy
into it by name or by label: one per team, or one per pull request, thrown away with it.

It needs KubeVela 1.12 or later and Kubernetes 1.33 or later.

## Install

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable vcluster
```

This installs the `vcluster/v1alpha1/vcluster` definition on the hub, and nothing else: each virtual cluster is a
release of vCluster's chart (0.38.1 by default), made by its component.

## Use

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: vcluster-payments
  namespace: vela-system
spec:
  components:
    - name: payments
      type: vcluster/v1alpha1/vcluster
      properties:
        isolation: true
        namespaces: [payments]
        cluster:
          labels: {team: payments, env: dev}
```

Once it's ready, `vela cluster list` shows `payments`, and a topology policy with
`clusterLabelSelector: {team: payments}` deploys into it.

The guide, with how registration keeps the credential out of KubeVela's records, virtual clusters on managed clusters,
access and deletion, is in [docs/index.md](docs/index.md), published at
https://kubevela.io/addons/catalog/vcluster/guide. Preview environments per pull request are in
[docs/previews.md](docs/previews.md).

## Disable

```shell
vela addon disable vcluster
```

KubeVela refuses while an Application uses the definition. Deleting those Applications deletes their virtual
clusters; each leaves its namespace behind, empty.
