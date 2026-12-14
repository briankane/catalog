# Linkerd (experimental)

Installs the [Linkerd](https://linkerd.io) service mesh from Linkerd's edge charts (`linkerd-crds` and
`linkerd-control-plane`, and `linkerd2-cni` with `cni=true`) into `linkerd`, on every cluster, or the ones `clusters`
names. Workloads join the mesh with one trait and get mutual TLS, per-route metrics and authorization policies.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable linkerd                            # edge 2026.12.3, with a generated trust anchor, kept
vela addon enable linkerd replicas=3 highAvailability=true
vela addon enable linkerd chartInstall=false         # the definitions alone, beside a Linkerd you run yourself
```

| Definition | Type | What it is |
| --- | --- | --- |
| `linkerd/v1alpha1/mesh` | Trait | Puts the component's pods in the mesh, in ingress mode for a gateway, or keeps them out |
| `linkerd/v1alpha1/authorization` | Trait | Who may call each of the component's ports, with paths open to any caller and an optional rate limit |

The definitions are the `v1alpha1` API line of the `linkerd` crate, so an Application names each in full, as
`type: linkerd/v1alpha1/mesh`.

Linkerd's open source project publishes edge releases only, roughly weekly, and this addon pins one: `version` takes
an edge chart version such as `2026.12.3` (edge-26.12.3), from `2026.6.3` on. Stable builds are Buoyant Enterprise for
Linkerd, which the addon doesn't install: run it your own way and enable the addon with `chartInstall=false`.

The trust anchor, the root every proxy's identity chains to, is copied from the Secret `linkerd-trust-anchor` in
`vela-system` when you make one, or generated on each cluster, and kept when the addon is disabled. cert-manager issues
the identity issuer from it, and the webhooks' certificates, so no key ever passes through KubeVela. The addon enables
cert-manager and gateway-api first, as Linkerd's certificates and mesh routes need them.

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. See [docs/index.md](docs/index.md).
