# secrets-store-csi-driver (experimental)

Installs the [Secrets Store CSI Driver](https://secrets-store-csi-driver.sigs.k8s.io), a Kubernetes SIG Auth project,
and the providers for the stores your pods read from: OpenBao, Azure Key Vault and AWS Secrets Manager. Pods mount
their secrets as files, fetched by the provider as the pod's own service account, so an Application names where a
secret lives and never holds its value. It goes into `kube-system` on every cluster, or the ones `clusters` names.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable secrets-store-csi-driver providers.openbao.version=0.30.8   # driver 1.6.2 and OpenBao's provider
vela addon enable secrets-store-csi-driver installWith=flux                   # through Flux HelmReleases; needs the fluxcd addon 4.0.0 or later
kubectl -n kube-system get daemonsets
```

| Definition | Type | What it is |
| --- | --- | --- |
| `secrets-store/v1alpha1/volume` | Trait | Mounts secrets from a provider into a component's containers, through a SecretProviderClass of its own or an existing one |
| `secrets-store/v1alpha1/class` | Component | A SecretProviderClass shared by a namespace's workloads, which the trait mounts by name |

Syncing to Kubernetes Secrets (`syncSecret`) and rotation (`rotation`) are off by default: the first lets the driver
write every Secret in the cluster, and the second is alpha upstream.

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `version` is an exact driver chart from 1.6.0; a Job applies
that release's CRDs, so they upgrade with it. Disabling leaves the CRDs and every SecretProviderClass; delete the
workloads that mount secrets first, since a pod that mounts one can't finish deleting while the driver is gone.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/secrets-store-csi-driver/guide.
