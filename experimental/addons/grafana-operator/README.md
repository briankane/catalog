# grafana-operator (experimental)

Installs [grafana-operator](https://grafana.github.io/grafana-operator/) from Grafana's own chart into
`grafana-operator`, on the hub, or the clusters `clusters` names. Its definitions let an app ship its Grafana
dashboards, data sources and folders beside its workloads, as components.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable grafana-operator                    # grafana-operator 5.26.0
vela addon enable grafana-operator installWith=flux   # through a Flux HelmRelease; needs the fluxcd addon 4.0.0 or later
```

The grafana addon enables it by default and registers its Grafana with it, which is where every definition puts what
it makes unless told otherwise. For any other Grafana, Grafana Cloud included, register it with an `instance`.

| Definition | Type | What it is |
| --- | --- | --- |
| `grafana-operator/v1alpha1/dashboard` | Component | A dashboard, from grafana.com, a URL, its JSON or a ConfigMap |
| `grafana-operator/v1alpha1/datasource` | Component | A data source, its password or token read from a Secret |
| `grafana-operator/v1alpha1/folder` | Component | A folder for dashboards |
| `grafana-operator/v1alpha1/instance` | Component | A Grafana the operator didn't deploy, for the others to go to |

No definition takes a credential's value: passwords, tokens and keys are read from a Secret the definition names.

Needs KubeVela 1.12 or later and Kubernetes 1.25 or later. `version` is an exact chart version, or a range within
major 5, from 5.21.1. The CRDs come from the chart's templates and upgrade with it; disabling leaves them, with every
dashboard, data source and folder in them.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/grafana-operator/guide.
