# Istio (experimental)

Installs the [Istio](https://istio.io) service mesh from Istio's own charts (base, istiod, the CNI agent and ztunnel)
into `istio-system`, on every cluster, or the ones `clusters` names. Workloads join the mesh by label, in ambient mode
or with sidecars, and get mutual TLS, authorization policies and Gateway API routing.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable istio                                         # Istio 1.32.1, ambient, revision 1-32
vela addon enable istio dataPlane=sidecar                       # sidecars only, nothing on the nodes
vela addon enable istio platform=k3s                            # the CNI paths k3s (and k3d) use
vela addon upgrade istio version=1.31.5 canaryVersion=1.32.1    # a new minor beside the old, as a canary
```

| Definition | Type | What it is |
| --- | --- | --- |
| `istio/v1alpha1/mesh` | Trait | Puts the component's pods in the mesh, ambient or with a sidecar, or keeps them out |
| `istio/v1alpha1/peer-authentication` | Component | The mutual TLS a namespace, or some of its workloads, accepts |
| `istio/v1alpha1/authorization-policy` | Trait | Who may reach the component, at its pods or at its waypoint |
| `istio/v1alpha1/waypoint` | Component | A waypoint, for HTTP rules in ambient mode |

The definitions are the `v1alpha1` API line of the `istio` crate, so an Application names each in full, as
`type: istio/v1alpha1/mesh`. Traffic into the cluster goes through the gateway-api addon's definitions, on a Gateway
of class `istio`; the addon enables gateway-api first.

Each Istio minor runs as a revision named for it. A patch upgrades in place; a new minor goes in as `canaryVersion`,
and the two swap. See [docs/canary-upgrades.md](docs/canary-upgrades.md).

This replaces 1.0.2, which installed Istio 1.11 from a chart repository that no longer resolves. There is no upgrade
from it: the upgrade refuses while its Istio is there, and [docs/upgrading.md](docs/upgrading.md) has the reinstall.
1.0.2's `istio-vs`, `istio-gateway` and `canary-traffic` traits stay, deprecated.

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. See [docs/index.md](docs/index.md).
