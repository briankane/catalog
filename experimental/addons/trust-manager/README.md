# trust-manager (experimental)

Installs [trust-manager](https://cert-manager.io/docs/trust/trust-manager/), which takes the CA certificates your apps
should trust and writes them as one bundle into a ConfigMap in every namespace, or those you pick. It goes into
`cert-manager` on every cluster, or the ones `clusters` names, beside the cert-manager addon, which issues its webhook
certificate and is enabled with it.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable trust-manager                    # chart v0.26.0, with the cert-manager addon 3.0.0 or later
vela addon enable trust-manager installWith=flux   # through a Flux HelmRelease; needs the fluxcd addon 4.0.0 or later
kubectl get bundles
```

| Definition | Type | What it is |
| --- | --- | --- |
| `trust-manager/v1alpha1/bundle` | Component | A Bundle: CA certificates from the trust namespace and the public roots, written to a ConfigMap in each namespace |
| `trust-manager/v1alpha1/trust` | Trait | Mounts a bundle into a component's containers and points `SSL_CERT_FILE` at it |

Sources are read from the trust namespace, `cert-manager` by default; no certificate is written into an Application.

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `version` is a chart version from v0.26.0, the first
without the compromised eMudhra roots, or a range within one minor. The Bundle CRD upgrades with the chart.
Disabling leaves the CRD, every Bundle and the ConfigMaps they wrote.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/trust-manager/guide.
