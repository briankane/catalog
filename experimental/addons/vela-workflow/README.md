# KubeVela Workflow (experimental)

Installs [KubeVela Workflow](https://github.com/kubevela/workflow) from the vela-workflow chart into `vela-system` on the
hub, or the clusters `clusters` names: the controller for `WorkflowRun`, a workflow with no Application around it, and
its admission webhook. It's the engine behind VelaUX's Pipelines.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable vela-workflow                            # controller 0.8.1 on the hub
vela addon enable vela-workflow watchEventListeners=true   # wake waiting runs from kube-trigger events
vela addon enable vela-workflow installWith=flux           # through a Flux HelmRelease; needs the fluxcd addon 4.0.0 or later
```

| Definition | Type | What it is |
| --- | --- | --- |
| `apply-app` | Workflow step | Applies an Application, inline or from a ConfigMap, and waits until it's running |
| `read-app` | Workflow step | Reads an Application into the step's outputs |
| `addon-operation` | Workflow step | Enables, upgrades or disables an addon with the vela CLI |
| `chat-gpt` | Workflow step | Deprecated: use `request` with a header from a Secret |

KubeVela's own step definitions work in a WorkflowRun as they are, and the chart leaves them alone.

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. Upgrading from 0.7.3 takes its controller over in place
with `migration.enabled=true`. Disabling leaves the `WorkflowRun` CRD, and every run in it.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/vela-workflow/guide.
