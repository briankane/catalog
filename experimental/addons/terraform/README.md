# Terraform (experimental)

Installs [terraform-controller](https://github.com/kubevela/terraform-controller), KubeVela's controller for
Terraform, from KubeVela's chart, as the Helm release `terraform-controller` in `vela-system`, on the hub, or the
clusters `clusters` names. Components apply Terraform or OpenTofu HCL, inline or from git, and their workloads read the
outputs from a Secret.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable terraform                       # terraform-controller 0.9.1, Jobs on Terraform 1.1
vela addon enable terraform runner=opentofu       # Jobs on OpenTofu 1.13; the one runner for arm64 nodes
vela addon enable terraform installWith=flux      # through a Flux HelmRelease; needs the fluxcd addon 4.0.0 or later
```

| Definition | Type | What it is |
| --- | --- | --- |
| `terraform/v1alpha1/configuration` | Component | HCL, inline or a module in git, applied by terraform-controller, outputs to a Secret |
| `terraform/v1alpha1/provider` | Component | A cloud's credentials for terraform-controller, from a Secret made elsewhere |

| Config template | What it is |
| --- | --- |
| `terraform-provider-aws`, `-azure`, `-gcp`, `-alibaba`, `-tencent` | A cloud's credentials, typed in, as a Secret and a Provider in `default` |
| `terraform-provider-custom` | Any other provider's credentials, as environment variables |

The Config templates take over from the `terraform-<cloud>` addons, which keep working beside this one.

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `version` is an exact chart version from 0.9.0. A Job
applies the chart's CRDs on every install and upgrade; disabling leaves them. Upgrading from 1.1.3 takes its release
over in place with `migration.enabled=true`.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/terraform/guide.
