# Flink Kubernetes Operator (experimental)

Installs the [Apache Flink Kubernetes Operator](https://github.com/apache/flink-kubernetes-operator) from Apache's
chart, into `flink-operator`, on every cluster, or the ones `clusters` names, with its admission webhook, whose
certificate comes from the cert-manager addon.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable flink-kubernetes-operator                    # operator 1.16.1
vela addon enable flink-kubernetes-operator installWith=flux   # through a Flux HelmRelease; needs the fluxcd addon 4.0.0 or later
```

| Definition | Type | What it is |
| --- | --- | --- |
| `flink/v1alpha1/deployment` | Component | A Flink cluster: an application cluster running one job, or a session cluster |
| `flink/v1alpha1/session-job` | Component | A job submitted to a session cluster |
| `flink/v1alpha1/snapshot` | Workflow step | A savepoint or checkpoint, taken now and waited for |
| `flink-cluster` | Component | 1.4.0's, kept for the Applications that use it; deprecated |

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `version` is an exact operator version from 1.13.0, from
`archive.apache.org`, where Apache keeps every release's chart. The operator's CRDs come from its release tag through
a Job and upgrade with it; disabling leaves them, with every Flink resource in them.

It upgrades 1.4.0, which installed through the fluxcd addon, in place with `migration.enabled=true`: see
`docs/upgrading.md`.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/flink-kubernetes-operator/guide.
