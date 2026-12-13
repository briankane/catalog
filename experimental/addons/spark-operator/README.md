# Spark Operator

Installs the [Kubeflow Spark Operator](https://www.kubeflow.org/docs/components/spark-operator/), which runs Apache
Spark on Kubernetes: one-off runs, scheduled runs and Spark Connect servers. The chart installs with the built-in
`helmchart` component on every cluster, or the ones `clusters` names, or through Flux or Argo CD; the addon applies the
operator's CRDs itself.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable spark-operator                          # the operator 2.6.1, serving every namespace
vela addon enable spark-operator gangScheduling=volcano   # with Volcano scheduling each run as a gang
```

| Definition | Type | What it is |
| --- | --- | --- |
| `spark/v1alpha1/application` | Component | A SparkApplication: one run |
| `spark/v1alpha1/scheduled-application` | Component | A ScheduledSparkApplication: runs on a schedule |
| `spark/v1alpha1/connect` | Component | A Spark Connect server |
| `spark/v1alpha1/service-account` | Component | What a namespace needs for its drivers to run |
| `spark/v1alpha1/wait` | Workflow step | Waits for a SparkApplication to complete, and fails if it fails |

The definitions are the `v1alpha1` API line of the `spark` crate, so an Application names them in full, as
`type: spark/v1alpha1/application`; a bare `application` is refused.

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. It replaces the older `spark-kubernetes-operator` addon:
see [Moving from spark-kubernetes-operator](docs/moving-from-spark-kubernetes-operator.md). The full guide is
[docs/index.md](docs/index.md).

## Tests

```shell
vela def test experimental/addons/spark-operator/tests
```
