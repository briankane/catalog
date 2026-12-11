# Argo Rollouts (experimental)

Installs [Argo Rollouts](https://argoproj.github.io/rollouts/) from the Argo project's argo-rollouts chart, into
`argo-rollouts`, on every cluster, or the ones `clusters` names, so a `webservice` can roll out a step at a time, as a
canary or blue-green, checking metrics along the way.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable argo-rollouts                     # argo-rollouts chart 2.43.12, Argo Rollouts 1.10.2
vela addon enable argo-rollouts gatewayAPI=true     # with the Gateway API traffic router plugin
vela addon enable argo-rollouts installWith=argo    # through an Argo CD Application; needs the argocd addon 1.0.0 or later
```

| Definition | Type | What it is |
| --- | --- | --- |
| `argo-rollouts/v1alpha1/rollout` | Trait | Rolls the component's Deployment out as a canary or blue-green |
| `argo-rollouts/v1alpha1/analysis-template` | Component | Metrics from Prometheus, Datadog or a web endpoint, and what passes |
| `argo-rollouts/v1alpha1/promote` | Workflow step | Takes a Rollout past the pause it waits at, or to the end |
| `argo-rollouts/v1alpha1/abort` | Workflow step | Sends a Rollout back to its stable version |
| `argo-rollouts/v1alpha1/wait` | Workflow step | Waits for a Rollout to be healthy, or paused |
| `argo-rollouts/v1alpha1/analysis` | Workflow step | Runs an analysis once, as a gate between environments |

No definition takes a credential's value: tokens and keys are read from a Secret the definition names.

Needs KubeVela 1.12 or later and Kubernetes 1.32 or later. `version` is a chart version from 2.43.0, exact or a range
within major 2. The CRDs come with the chart and upgrade with it; disabling always leaves them, with every Rollout in
them. Take the `rollout` trait off an app only after scaling its Deployment back up: the guide says how.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/argo-rollouts/guide.
