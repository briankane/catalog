# Sealed Secrets (experimental)

Installs Bitnami's [Sealed Secrets](https://github.com/bitnami/sealed-secrets) controller, which unseals
SealedSecrets into Secrets with a private key that never leaves the cluster. It goes into `kube-system` as
`sealed-secrets-controller`, where `kubeseal` looks with no flags, on every cluster, or the ones `clusters` names.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable sealed-secrets                    # chart 2.22.0, controller 0.41.2
vela addon enable sealed-secrets installWith=flux   # through a Flux HelmRelease; needs the fluxcd addon 4.0.0 or later
kubeseal --fetch-cert                               # the cluster's public certificate
```

| Definition | Type | What it is |
| --- | --- | --- |
| `sealed-secrets/v1alpha1/secret` | Component | A SealedSecret: values sealed with kubeseal, unsealed on the cluster into a Secret of the same name |

Only ciphertext goes in an Application: the component takes no plaintext of any kind, and KubeVela never sees the
Secret the controller writes.

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `version` is an exact chart version from 2.19.0. The
SealedSecret CRD comes from the chart's release tag through a Job and upgrades with it. Disabling leaves the CRD,
every SealedSecret and its Secret, and the controller's sealing keys in `kube-system`, so enabling again unseals
everything sealed before. Back the keys up: without them, nothing sealed can be read again.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/sealed-secrets/guide.
