# Capsule (experimental)

Installs [Capsule](https://projectcapsule.dev), the multi-tenancy operator, from its own chart: it groups namespaces
into tenants whose owners create their own namespaces, and holds each tenant to its namespace count, quotas, classes
and registries. It goes into `capsule-system`, on every cluster, or the ones `clusters` names.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable capsule                                   # the capsule chart 0.16.0, Capsule 0.16.0
vela addon enable capsule replicas=2 highAvailability=true  # what any cluster that matters should run
vela addon enable capsule installWith=flux                  # through a Flux HelmRelease; needs the fluxcd addon 4.0.0 or later
```

Capsule's webhooks fail closed: while it is down, nobody can create a namespace anywhere on the cluster.

| Definition | Type | What it is |
| --- | --- | --- |
| `capsule/v1alpha1/tenant` | Component | A Tenant, with its owners, namespace count, quotas, classes and registries; kept from deletion by default |
| `capsule/v1alpha1/namespace` | Component | A namespace in a tenant, created as the Application's author |
| `capsule/v1alpha1/tenant-owner` | Component | A user, group or ServiceAccount that tenants take as an owner by its labels |

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `version` is a chart version from 0.16.0. Capsule decides
by who asks, so whether an Application can make a tenant's namespaces depends on how KubeVela runs: the guide's
"KubeVela and Capsule" section has both setups and what each costs.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/capsule/guide.
