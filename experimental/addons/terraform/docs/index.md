---
title: Terraform
---

The terraform addon installs [terraform-controller](https://github.com/kubevela/terraform-controller), KubeVela's own
controller for Terraform. An Application describes a cloud resource as HCL, written inline or kept in git, and the
controller runs `terraform apply` for it in a Job, keeps the state in the cluster, and writes the outputs (an endpoint,
a password, an ARN) to a Secret that the app's workloads read. Deleting the component runs `terraform destroy`.

Two definitions, the `v1alpha1` API line of the `terraform` crate, do the work:
[`configuration`](/addons/catalog/terraform/definitions/terraform-v1alpha1-configuration) applies a module, and
[`provider`](/addons/catalog/terraform/definitions/terraform-v1alpha1-provider) gives the controller a cloud's
credentials from a Secret you make. An Application names each in full, as `terraform/v1alpha1/configuration`; see
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named.

Credentials typed in by hand go in a Config instead: the addon ships a Config template for each cloud,
`terraform-provider-aws` and the rest, which writes the Secret and the Provider together.

Crossplane provisions cloud resources too. Pick this addon when you already have Terraform modules, or want HCL;
pick [crossplane](/addons/catalog/crossplane/) for cloud APIs served as Kubernetes resources. A pipeline running the
`terraform` CLI ([argo-workflows](/addons/catalog/argo-workflows/), [tekton](/addons/catalog/tekton/)) suits a flow
where a person reviews each plan; here the platform owns the state and applies every change.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable terraform
```

This installs the terraform-controller chart `0.9.1` from `https://kubevela.github.io/charts` as the Helm release
`terraform-controller` in `vela-system`, on the hub. Check it is running:

```shell
vela status addon-terraform -n vela-system
kubectl -n vela-system get deploy terraform-controller
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.33 or later. `chartInstall=false` installs the definitions and
the Config templates alone, beside a terraform-controller 0.9 or later you run another way.

The controller runs where `clusters` says, the hub alone by default. An Application placing a `configuration` on
another cluster needs the controller there too: `vela addon enable terraform clusters=local,prod-east`.

### The runner

Each apply and destroy runs in a Job, from the image `runner` picks:

| `runner` | Runs | Image architectures |
| --- | --- | --- |
| `terraform-1.1` (default) | Terraform 1.1.9, as the chart does | amd64 |
| `terraform-1.5` | Terraform 1.5.5, the last Terraform under the MPL | amd64 |
| `opentofu` | OpenTofu 1.13.9, with `terraform` linked to `tofu` | amd64, arm64 |

The OpenTofu image is still an alpha (`oamdev/docker-terraform:1.3.0-alpha.1`); it becomes the default for new
installs once its 1.3.0 is out. OpenTofu takes its providers from `registry.opentofu.org`, reads state Terraform
wrote, and no longer bundles the alicloud provider, so a Configuration using alicloud without a version pin jumps to
alicloud 2.x: pin it with `~> 1.187`.

On a cluster whose nodes are all arm64, such as k3d on an Apple silicon Mac, pick `opentofu`: the Terraform images
are amd64 only. On a cluster with nodes of both kinds, keep the Jobs on amd64 nodes instead:

```shell
vela addon enable terraform 'jobNodeSelector.kubernetes\.io/arch=amd64'
```

`runner` only moves forward, from Terraform 1.1 to 1.5 to OpenTofu: an older release isn't promised to read state a
newer one wrote, so the addon refuses going back. `runnerImage` sets an image of your own, such as one with the
providers built in for a cluster with no internet, and is never compared, so it is also the deliberate way back. A
running Configuration picks up a new runner at its next apply, when its HCL or variables change.

### Where the Jobs run

By default each Configuration's Jobs run in its own namespace, beside a Secret holding its Provider's credentials as
environment variables, so anyone who can read Secrets in an app's namespace can read the cloud credentials its
Configurations use. `jobNamespace` runs every Job in one namespace instead, such as `vela-system`:

```shell
vela addon enable terraform jobNamespace=vela-system
```

Any git, registry or `.terraformrc` Secret or ConfigMap a Configuration names must then be in that namespace too.
Once set, `jobNamespace` can move to another namespace but can't be unset: terraform-controller then keys each
Configuration's state by its UID, and has no way back.

Set on a live install, it moves each Configuration's state over without a new apply. Each one's last Job and its
`variable-<name>` Secret, with the Provider's credentials, stay in the app's namespace until the Configuration is
deleted. To clear them sooner:

```shell
kubectl -n <namespace> delete job <name>-apply
kubectl -n <namespace> delete secret variable-<name>
```

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later; `installWith=argo`
writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the experimental registry, and
the addon enables either dependency when it is missing.

```shell
vela addon enable terraform installWith=flux
```

### CRDs

The chart keeps terraform-controller's two CRDs, `configurations` and `providers` in `terraform.core.oam.dev`, in
`crds/`, which Helm never upgrades. So on every installer a Job applies the CRDs of the chart version being installed,
from the project's repository, before the chart; the chart itself installs without them. `crdsURL` points the Job at
a mirror. Disabling the addon leaves the CRDs.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/terraform/parameters) page. For a
chart setting with no parameter, the hidden `values` parameter passes
[chart values](https://github.com/kubevela/terraform-controller/blob/v0.9.1/chart/values.yaml) as they are, such as
`values.githubBlocked="'true'"` to fetch Terraform's providers through a mirror. They override what the parameters
set. Nothing checks them, so use it at your own risk.

`jobResources` sizes each Job's pod, not the controller's. The chart has no settings for the controller's own pod
(resources, node selector, tolerations, pull secrets) nor for leader election, so the addon runs one replica and offers
none of them.

Already running terraform-controller, from a `helm install`, your own Argo CD Application or a Flux HelmRelease?
[Already running terraform?](/addons/catalog/terraform/already-running) has what the addon does with it, what it
refuses, and how to hand it over.

## Credentials

Each cloud's credentials are a Config, made from the addon's template for that cloud:

| Template | Fields |
| --- | --- |
| `terraform-provider-aws` | an access key's ID and secret, a session token for temporary credentials, the region |
| `terraform-provider-azure` | a service principal's client ID and secret, the subscription and tenant IDs |
| `terraform-provider-gcp` | a service account's JSON key, the project, the region |
| `terraform-provider-alibaba` | an AccessKey's ID and secret, an STS token, the region |
| `terraform-provider-tencent` | an API key's SecretId and SecretKey, the region |
| `terraform-provider-custom` | environment variables by name, and a region |

Each writes the credentials to the Config's Secret, and beside it a Provider that reads them, named for the
template's `name` field. A Configuration names the Provider, with its namespace, in its `provider`; one naming none uses
the Provider `default` in namespace `default`. So make the Config for that one in `default`:

```shell
vela config create aws -n default -t terraform-provider-aws name=default region=eu-west-1 \
  accessKeyID=AKIA... secretAccessKey=...
```

A Config made on VelaUX's Configs page lands in `vela-system`, and its Provider with it: a Configuration names it as
`provider: {name: <name>, namespace: vela-system}`. VelaUX's cloud Targets list only the Providers in `default`.

The Configs are sensitive, so VelaUX never shows the values again, and they never pass through an Application.

Clouds with no template of their own go through `terraform-provider-custom`, whose variables terraform-controller
passes to the Terraform Jobs as they are. The ones its Terraform providers read:

| Cloud | Variables |
| --- | --- |
| Baidu Cloud | `BAIDUCLOUD_ACCESS_KEY`, `BAIDUCLOUD_SECRET_KEY` |
| UCloud | `UCLOUD_PRIVATE_KEY`, `UCLOUD_PUBLIC_KEY`, `UCLOUD_PROJECT_ID` |
| Elastic Cloud | `EC_API_KEY` |
| vSphere | `VSPHERE_USER`, `VSPHERE_PASSWORD`, `VSPHERE_SERVER` |
| Huawei Cloud | `HW_ACCESS_KEY`, `HW_SECRET_KEY` |
| Cloudflare | `CLOUDFLARE_API_TOKEN` |

```shell
vela config create cloudflare -n default -t terraform-provider-custom name=cloudflare env.CLOUDFLARE_API_TOKEN=...
```

Credentials kept in a vault or written by GitOps skip the Config: make the Secret there, in the shape terraform-controller
reads, and point a [`provider`](/addons/catalog/terraform/definitions/terraform-v1alpha1-provider) component at it.

The older `terraform-<cloud>` addons (terraform-aws and the rest) keep working beside this one: their Configs, their
Providers and their definitions are untouched, and both can be enabled while you move over.

## Using it

A module whose providers need no credentials, written inline, its outputs read by a web service:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: pet-name
  namespace: default
spec:
  components:
    - name: pet-name
      type: terraform/v1alpha1/configuration
      properties:
        noCredentials: true
        source:
          hcl: |
            resource "random_pet" "name" {
              length = 2
            }
            resource "random_password" "token" {
              length = 16
            }
            output "name" {
              value = random_pet.name.id
            }
            output "token" {
              value     = random_password.token.result
              sensitive = true
            }
        connectionSecret: pet-name
    - name: hello
      type: webservice
      dependsOn:
        - pet-name
      properties:
        image: busybox:1.36
        cmd:
          - sh
          - -c
          - echo "hello, $PET" && sleep 3600
        env:
          - name: PET
            valueFrom:
              secretKeyRef:
                name: pet-name
                key: name
```

`vela status pet-name` says `Available, 2 outputs` once the apply has finished, and `hello` starts after it. The
[`configuration`](/addons/catalog/terraform/definitions/terraform-v1alpha1-configuration) page has a module from git
with a cloud Provider, and what to know about state and outputs.

terraform-controller copies every output into the Configuration's own status as plain text, sensitive ones included
(terraform-controller#82), so anyone who can read Configurations in a namespace can read them. The addon's status
details name the outputs and never carry their values.

## Upgrading

[Upgrading](/addons/catalog/terraform/upgrading) covers moving to a newer chart, and the upgrade from terraform 1.1.3,
which needs `migration.enabled=true`.

## Disabling

Delete the Applications with Configurations first, and wait for their destroy Jobs to finish. KubeVela refuses to
disable the addon while an Application uses one of its definitions, but it can't see Configurations made another way,
such as by the older `terraform-<cloud>` addons' definitions. Disabled under a live Configuration, the controller goes,
the Configuration keeps its finalizer, the cloud resources stay up, and its namespace sticks in Terminating if deleted.

```shell
vela addon disable terraform
```

What stays behind, on each cluster the controller ran on:

- the CRDs, and any Configuration and Provider left in them;
- the state Secrets, `tfstate-default-*` in `vela-system`;
- the connection Secrets Configurations wrote, in their apps' namespaces;
- the Configs made from the addon's templates, with their Secrets and Providers: the Configs show `the template does
  not exist` until the addon is back;
- what the controller made for its Jobs, for each namespace a Job ran in: the ServiceAccount
  `tf-executor-service-account` there, and the ClusterRole `<namespace>-tf-executor-clusterrole` and its
  ClusterRoleBinding `<namespace>-tf-executor-clusterrole-binding`.

```shell
kubectl get configurations.terraform.core.oam.dev -A
kubectl -n vela-system get secrets -o name | grep tfstate-default-
```

A Configuration left behind with no controller can only go by dropping its finalizer, which **abandons its cloud
resources**: they keep running, and are billed, with nothing left that tracks them. Re-enable the addon and delete it
properly if you can.

```shell
kubectl -n <namespace> patch configurations.terraform.core.oam.dev <name> --type=merge -p '{"metadata":{"finalizers":null}}'
```
