# cluster-api

[Cluster API](https://cluster-api.sigs.k8s.io) makes Kubernetes clusters declaratively, from a ClusterClass. This addon
installs it on the hub through its operator, and gives Applications a `cluster` component that makes a cluster and
registers it with KubeVela, so Applications can deploy into it by name or by label.

It needs KubeVela 1.12 or later, Kubernetes 1.33 or later, and the cert-manager addon, which it installs first.

## Install

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable cluster-api
```

This installs the operator, Cluster API v1.14.5 with the kubeadm providers, and the `cluster-api/v1alpha1/cluster`
definition. Turn on infrastructure with `infrastructure.docker`, `infrastructure.aws`, `infrastructure.azure` or
`infrastructure.gcp`, k3s with `bootstrap.k3s`, and anything else clusterctl knows with `extraProviders`.

## Use

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: cluster-dev
  namespace: vela-system
spec:
  components:
    - name: dev
      type: cluster-api/v1alpha1/cluster
      properties:
        class: quick-start
        kubernetesVersion: v1.34.0
        workers:
          - name: md-0
            class: default-worker
            replicas: 1
```

Once it's available, `vela cluster list` shows `dev`, and Applications deploy into it with a topology policy.

Removing the component deletes the cluster and its machines: keep one you can't lose with a `garbage-collect` rule on
its `Cluster`, as the docs show.

## Docs

- [Cluster API](./docs/index.md): install, make a cluster, registration, node pools, upgrades, disabling
- [Security](./docs/security.md): what sits on the hub, what registering adds, taking access away
- [ClusterClasses](./docs/classes.md): where to find one, and CAPD for development
- [The `cluster` definition](./docs/definitions/cluster-api-v1alpha1-cluster.md)
