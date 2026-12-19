# karmada

[Karmada](https://karmada.io) places Kubernetes workloads across many clusters: by name, label or region, with replicas
divided by spare capacity and failover between members. This addon runs a Karmada control plane on the hub, through
the Karmada operator, and registers it with KubeVela as a cluster, so an Application placed there is handed to Karmada.

It needs KubeVela 1.12 or later and Kubernetes 1.33 or later.

## Install

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable karmada
```

## Use

- `karmada/v1alpha1/member-grant`, on the hub: grants a member and the namespaces that may place onto it.
- `karmada/v1alpha1/member`, on the member: runs `karmada-agent` in pull mode.
- `karmada/v1alpha1/propagation` and `karmada/v1alpha1/override`: traits placing a component through Karmada.
- `karmada/v1alpha1/control-plane`: a further control plane, for the operator alone.

See [the docs](docs/index.md).
