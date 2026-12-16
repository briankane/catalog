# chaos-mesh (experimental)

Installs [Chaos Mesh](https://chaos-mesh.org), which injects faults into running pods (kills, network delay and loss,
CPU and memory stress, HTTP errors) so you can prove an application survives them. It goes into `chaos-mesh` on the
hub, or on the clusters `clusters` names, with a workflow step that runs an experiment as part of a rollout and a trait
for a recurring game day.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable chaos-mesh                   # chart 2.8.10, for containerd
vela addon enable chaos-mesh runtime=k3s       # on k3s, RKE2 or k3d
kubectl annotate namespace shop chaos-mesh.org/inject=enabled
```

| Definition | Type | What it is |
| --- | --- | --- |
| `chaos-mesh/v1alpha1/experiment` | Workflow step | Runs one fault against the Application's pods, with an optional HTTP check, and passes once they come through it |
| `chaos-mesh/v1alpha1/schedule` | Trait | Runs a fault against the component's pods on a cron schedule |

Both keep to their Application's own namespace and pods, and Chaos Mesh injects only into namespaces annotated
`chaos-mesh.org/inject=enabled` unless `filterNamespaces=false`.

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `version` is an exact chart version from 2.8.0. A Job
applies the release's CRDs on every install and upgrade; disabling leaves them.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/chaos-mesh/guide.
