# KubeRay

Installs [KubeRay](https://docs.ray.io/en/latest/cluster/kubernetes/index.html), the operator that runs
[Ray](https://www.ray.io) on Kubernetes: Ray clusters for interactive work, batch jobs on clusters made for them, and
Ray Serve applications upgraded with no downtime. The chart installs with the built-in `helmchart` component on every
cluster, or the ones `clusters` names, or through Flux or Argo CD; the addon applies KubeRay's CRDs itself.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kuberay                          # KubeRay 1.8.0
vela addon enable kuberay batchScheduler=volcano   # with Volcano, for gang-scheduled Ray clusters
```

| Definition | Type | What it is |
| --- | --- | --- |
| `kuberay/v1alpha1/ray-cluster` | Component | A Ray cluster that stays up, scaled by Ray's autoscaler if asked |
| `kuberay/v1alpha1/ray-job` | Component | A Ray job on a cluster made for it, deleted when the job finishes |
| `kuberay/v1alpha1/ray-service` | Component | Ray Serve applications, upgraded by a new cluster with no downtime |
| `kuberay/v1alpha1/wait` | Workflow step | Waits for a RayJob to succeed, and fails if it fails |

The definitions are the `v1alpha1` API line of the `kuberay` crate, so an Application names them in full, as
`type: kuberay/v1alpha1/ray-job`; a bare `ray-job` is refused.

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. The Ray dashboard is reached by port forward only; see the
[addon docs](docs/index.md#reaching-the-dashboard). Ray's token auth covers its metrics ports too, so a scrape needs
the token: `authSecret` names a Secret to share it, as [Metrics](docs/index.md#metrics) shows. Disabling the addon leaves the CRDs and every Ray cluster running.

## Tests

```shell
vela def test experimental/addons/kuberay/tests
```
