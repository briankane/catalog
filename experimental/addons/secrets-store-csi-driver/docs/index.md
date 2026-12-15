---
title: Secrets Store CSI Driver
---

The secrets-store-csi-driver addon installs the [Secrets Store CSI Driver](https://secrets-store-csi-driver.sigs.k8s.io),
a Kubernetes SIG Auth project, and the providers for the secret stores your pods read from: OpenBao, Azure Key Vault and
AWS Secrets Manager. A pod mounts its secrets as files, fetched from the store when it starts, as its own service
account. An Application names where a secret lives, never the secret, so no value passes through KubeVela or lands in
its records.

The addon's two definitions are the `v1alpha1` API line of the `secrets-store` crate, so an Application names them in
full, as `secrets-store/v1alpha1/volume` and `secrets-store/v1alpha1/class`; the installed definitions are
`secrets-store-v1alpha1-volume` and `secrets-store-v1alpha1-class`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named, and the
reference pages for the [volume trait](/addons/catalog/secrets-store-csi-driver/definitions/secrets-store-v1alpha1-volume)
and the [class component](/addons/catalog/secrets-store-csi-driver/definitions/secrets-store-v1alpha1-class) for their
fields.

## Install

The addon is in the catalog's experimental registry, which the first command below adds. The driver does nothing
without a provider, so switch on the ones you need. Setting any field of a provider switches it on; on the command
line, name its chart version, since the CLI takes no empty object:

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable secrets-store-csi-driver providers.openbao.version=0.30.8
```

This installs the driver chart `1.6.2` into `kube-system` on every cluster, or the ones `clusters` names, and each
provider beside it from its own chart and repository:

| Provider | Switch | Chart | Signs in as |
| --- | --- | --- | --- |
| OpenBao | `providers.openbao` | `openbao` 0.30.8, with only its CSI provider on | the pod's service account, through OpenBao's Kubernetes sign-in |
| Azure Key Vault | `providers.azure` | `csi-secrets-store-provider-azure` 1.8.2, without the driver it bundles | Microsoft Entra Workload ID, or the node's managed identity |
| AWS Secrets Manager and Parameter Store | `providers.aws` | `secrets-store-csi-driver-provider-aws` 3.2.0, without the driver it bundles | IAM roles for service accounts, or EKS Pod Identity |

The OpenBao provider talks to the [openbao addon](/addons/catalog/openbao/guide)'s server by default;
`providers.openbao.address` points it at any other OpenBao. Google Secret Manager publishes no chart: on GKE, turn on
the Secret Manager add-on, which installs both the driver and Google's provider, and enable this addon with
`chartInstall=false`. Other providers, such as Akeyless or Conjur, install from their own charts and are named in the
volume's `source.custom`.

```shell
vela status addon-secrets-store-csi-driver -n vela-system
kubectl -n kube-system get daemonsets
```

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `version` takes an exact driver chart from 1.6.0,
the first that rotates secrets through the kubelet rather than a controller of its own. The CRDs are applied by a Job
from the driver's release for that version, ahead of the charts, so they upgrade with the driver. The driver's pods are
privileged and mount the kubelet's pod directory, which is why they run in `kube-system`; another `namespace` needs the
`privileged` Pod Security level.

On AKS, EKS and GKE the cloud can install the driver as a managed add-on, which owns it. There, enable with
`chartInstall=false`, which installs the definitions alone.

### Installing with Flux or Argo CD

`installWith=flux` installs each chart through a Flux HelmRelease (needs the fluxcd addon 4.0.0 or later), with a
HelmRepository for each chart repository, and `installWith=argo` through an Argo CD Application per chart (needs the
argocd addon 1.0.0 or later). Either addon is enabled first if it isn't already.

### Parameters

The [parameters page](/addons/catalog/secrets-store-csi-driver/parameters) lists every parameter. `values` is keyed by
chart name, `secrets-store-csi-driver` for the driver and the provider's chart name for each provider, and takes any of
that chart's own values, applied over what the parameters set, such as the driver's
[values](https://github.com/kubernetes-sigs/secrets-store-csi-driver/blob/v1.6.2/charts/secrets-store-csi-driver/README.md)
`windows.enabled` for Windows nodes, or `logVerbosity`.

## Mounting secrets

The volume trait names a provider and the objects to read, and mounts them read-only at `/mnt/secrets-store`, one file
each. With the openbao addon, a pod in `shop` reads its own namespace's folder with the addon's `apps` role:

```shell
bao kv put secret/apps/shop/db username=shop password="$(openssl rand -base64 24)"
```

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: storefront
      type: webservice
      properties:
        image: busybox:1.37
        cmd: ["sleep", "infinity"]
      traits:
        - type: secrets-store/v1alpha1/volume
          properties:
            source:
              openbao:
                objects:
                  - name: password
                    key: db
                    field: password
```

The pod starts once the provider has written `/mnt/secrets-store/password`. The trait writes a SecretProviderClass,
`storefront-secrets`, holding the role and the path `secret/data/apps/shop/db`, and nothing else: the value is fetched
by the provider on the node, as the pod's service account, so OpenBao refuses a pod in another namespace, whatever its
Application says.

If the fetch fails, the pod waits in `ContainerCreating`, and its events give the provider's error. The trait can't
see that: a trait's status reads only what it rendered, so it says what it mounts.

```shell
kubectl -n shop describe pod -l app.oam.dev/component=storefront | grep FailedMount
kubectl -n shop get secretproviderclasspodstatuses
```

The [volume trait's page](/addons/catalog/secrets-store-csi-driver/definitions/secrets-store-v1alpha1-volume) has Azure
and AWS examples. For a class several workloads share, or one a platform team writes for app teams to mount by name,
use the [class component](/addons/catalog/secrets-store-csi-driver/definitions/secrets-store-v1alpha1-class) and the
trait's `source.existing`.

### Secrets as environment variables

Files are what the driver does best. An app that reads its configuration from environment variables can have the driver
write a Kubernetes Secret from the mounted objects as well, through the trait's `secrets`, and read that with
`secretKeyRef`. It costs two things, so it's off unless the addon's `syncSecret` is on:

- the driver may then read and write every Secret in the cluster;
- the Secret is there only while a pod mounts the class, and the driver deletes it with the last one, so it can't be
  shared beyond those pods.

If what you want is Secrets kept in step with a store, the [external-secrets addon](/addons/catalog/external-secrets/guide)
does that directly:

| You want | Use |
| --- | --- |
| Secrets in pods as files, never stored in the cluster | this addon |
| Kubernetes Secrets synced from a store, for env vars or many readers | external-secrets |
| Secrets kept in Git, encrypted | the [sealed-secrets addon](/addons/catalog/sealed-secrets/guide) |

### Rotation

With `rotation` on, the kubelet asks the driver to mount each volume again from time to time, at least
`rotationInterval` apart, and the provider fetches the values again, so a changed secret reaches running pods. It's
alpha upstream, and off by default. A `subPath` mount never sees the change, and an app that reads a value once at start
needs a restart: the [reloader addon](/addons/catalog/reloader/guide) can do that, with its chart's
`enableCSIIntegration` value turned on through its `values`.

### Providers that need credentials of their own

The OpenBao, Azure and AWS providers sign in as the pod. A provider that needs a credential of its own, such as an Azure
service principal or an Akeyless access key, reads it from a Secret you make in the pod's namespace, labelled
`secrets-store.csi.k8s.io/used=true`, and named in the trait's `nodePublishSecret`. The trait takes its name only, and
refuses a `source.custom` parameter that looks like a credential.

## Next door

The openbao addon's own chart can install the OpenBao CSI provider too. Leave it off there when this addon's
`providers.openbao` is on: both would serve the driver on one socket.

The older experimental `azure-keyvault-csi` addon renders a similar class for Azure Key Vault, with the node's managed
identity only, and installs nothing. Its trait maps onto the volume trait like this:

| azure-keyvault-csi | secrets-store/v1alpha1/volume |
| --- | --- |
| `keyvaultName`, `tenantId` | `source.azure.vaultName`, `source.azure.tenantId` |
| `userAssignedIdentityID` | `source.azure.identity: vm` and `source.azure.clientId` |
| `subscriptionId` | not needed: the provider never read it |
| `keys: [{name, type, alias}]` | `source.azure.objects`, the same fields |
| mount `/mnt/secrets-store`, volume `secrets-store` | the defaults |

## Fleets

The driver and its providers run on every cluster the addon goes to, and a pod reads from whatever store its cluster's
provider reaches. OpenBao's address, the Azure tenant and the AWS region are the same on every cluster: one value spans
them all.

## Already running

A plain `helm install csi-secrets-store secrets-store-csi-driver/secrets-store-csi-driver -n kube-system`, as the
driver's docs give it, is taken over in place with `releaseName=csi-secrets-store`, with no provider in the same
enable; switch providers on with an upgrade after. A provider chart installed with the driver it bundles (Azure's and
AWS's docs install it that way) holds the same driver objects, so Helm refuses ours: keep it and enable with
`chartInstall=false`, or upgrade it with its bundled driver off (`--set secrets-store-csi-driver.install=false`) and
then enable. See [Already running secrets-store-csi-driver?](./already-running.md) for releases Argo CD or Flux
already manage.

## Disabling

```shell
vela addon disable secrets-store-csi-driver
```

KubeVela refuses while an Application uses either definition, naming it. Disabling uninstalls the driver and every
provider. It leaves, on every installer and every cluster:

- The two CRDs, and every SecretProviderClass in them.
- Running pods' mounted files. A new pod that mounts a class waits in `ContainerCreating`, with "driver name
  secrets-store.csi.k8s.io not found in the list of registered CSI drivers".
- Pods that mount a class and are deleted after, which never finish: the kubelet needs the driver to unmount their
  volumes, so they stop and stay listed until the addon is enabled again. Delete the workloads that mount secrets, and
  let their pods go, before disabling.
- Synced Secrets, until their last pod goes.
- `openbao-csi-provider-hmac-key` in `kube-system`, made by the OpenBao provider when it started.

To install the driver another way afterwards, from a chart that carries the CRDs, pass `--skip-crds` to Helm, or
delete the CRDs first: Helm 4 refuses CRDs another manager applied.

To remove them by hand:

```shell
kubectl delete secretproviderclasses --all-namespaces --all
kubectl delete crd secretproviderclasses.secrets-store.csi.x-k8s.io secretproviderclasspodstatuses.secrets-store.csi.x-k8s.io
kubectl -n kube-system delete secret openbao-csi-provider-hmac-key
```
