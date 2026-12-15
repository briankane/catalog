# Cilium (experimental)

Network policy for Applications over [Cilium](https://cilium.io/): a trait that writes a CiliumNetworkPolicy over a
component, allowing other components of the app, pods, namespaces, Cilium's entities, CIDRs and DNS names, by port and
by HTTP method and path, and a component that writes a CiliumClusterwideNetworkPolicy baseline over many namespaces.

The addon doesn't install Cilium: Cilium is the cluster's CNI and comes with the cluster. A check step waits until each
cluster in `clusters` (the hub by default) runs Cilium 1.18 or later, then the definitions are released.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable cilium
vela addon enable cilium clusters='{local,eu-1}'   # check the spokes you'll place policies on too
```

| Definition | Type | What it is |
| --- | --- | --- |
| `cilium/v1alpha1/network-policy` | Trait | A CiliumNetworkPolicy over the component's pods |
| `cilium/v1alpha1/cluster-policy` | Component | A CiliumClusterwideNetworkPolicy over namespaces by name, by label or all, leaving `kube-system` and `vela-system` out |

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. Disabling removes the definitions and leaves Cilium as it
was.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/cilium/guide.
