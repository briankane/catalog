---
title: Spark Operator
---

The spark-operator addon installs the [Kubeflow Spark Operator](https://www.kubeflow.org/docs/components/spark-operator/),
which runs [Apache Spark](https://spark.apache.org) on Kubernetes. A Spark run is a SparkApplication: the operator
submits it with `spark-submit`, the driver pod starts the executor pods it asks for, and the operator follows the run to
the end and reports how it went. A ScheduledSparkApplication makes one on a schedule, and a SparkConnect keeps a Spark
Connect server up for notebooks and applications to attach to.

The addon's definitions cover each of those, and what a namespace needs to run them:

- `spark/v1alpha1/application`, a SparkApplication: one run of a jar, a Python file or an R script;
- `spark/v1alpha1/scheduled-application`, a ScheduledSparkApplication: the same, on a schedule;
- `spark/v1alpha1/connect`, a SparkConnect server;
- `spark/v1alpha1/service-account`, the service account Spark drivers run as in a namespace, with the Role they need;
- `spark/v1alpha1/wait`, a workflow step that waits for a run to finish, so later steps run on its output.

They are the `v1alpha1` API line of the `spark` crate, so an Application names each one in full, as
`spark/v1alpha1/application`; the installed definition is `spark-v1alpha1-application`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/spark-operator/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable spark-operator
```

This installs the operator `2.6.1` from its chart at `https://kubeflow.github.io/spark-operator` into
`spark-operator`, on every cluster, or the ones `clusters` names: the controller, which submits and follows runs, and
the webhook, which puts each run's volumes, tolerations and affinity onto its pods. Check it is running:

```shell
vela status addon-spark-operator -n vela-system
```

The addon needs KubeVela 1.12 or later, and the Kubernetes KubeVela 1.12 supports, 1.33 or later.

`version` takes an exact chart version, `2.6.0` or later on the 2.x line. Earlier charts are refused: 2.5.1 and before
let anyone who can create a SparkApplication get a pod of their own shape into another namespace
([GHSA-3wmx-6347-72vv](https://github.com/kubeflow/spark-operator/security/advisories/GHSA-3wmx-6347-72vv)), and 2.6.0
is the first to take the namespace selector the addon writes. A range is refused on every installer, since the addon
applies the CRDs of one release.

### CRDs

The addon applies the operator's three CRDs (SparkApplication, ScheduledSparkApplication and SparkConnect) from the
release's tag on GitHub, server-side, with a Job of its own, before the chart installs; the chart installs none, on
every installer. The chart keeps them in `crds/`, which Helm never upgrades, and two of them are over 800 KiB, so an
upgrade through the chart would leave them behind. An upgrade applies the new release's CRDs first. `crdsURL` points
the Job at a mirror of `raw.githubusercontent.com`.

### Which namespaces it serves

The operator runs SparkApplications in every namespace, which is where KubeVela applications land. To narrow it, name
the namespaces, or a label they carry:

```shell
vela addon enable spark-operator 'jobNamespaces=[team-a,team-b]'
vela addon enable spark-operator 'jobNamespaceLabels={"spark.example.com/enabled":"true"}'
```

With `jobNamespaces` alone, the operator's access is a Role in each of those namespaces; with every namespace or a
label, it is cluster-wide. A SparkApplication in a namespace the operator doesn't serve is never picked up: its
component stays at `Waiting for the Spark operator to pick it up`, which is the sign to check these two settings.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later;
`installWith=argo` writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the
experimental registry, and the addon enables either dependency when it is missing. The CRDs come from the addon's Job
on these installers too. On Argo CD, the Application leaves the webhook configurations' `caBundle` out of its diff,
since the webhook writes its own certificate there.

```shell
vela addon enable spark-operator installWith=flux
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/spark-operator/parameters) page. A
parameter left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no
parameter, the hidden `values` parameter passes
[chart values](https://github.com/kubeflow/spark-operator/blob/v2.6.1/charts/spark-operator-chart/values.yaml) as they
are, such as `controller.logLevel` or `controller.uiIngress`. They override what the parameters set. Nothing checks
them, so use it at your own risk.

`replicas` scales the controller and the webhook together; above one, each elects a leader, and `highAvailability`
adds a PodDisruptionBudget for each, so a node drain leaves one running. Each submission runs `spark-submit`, a JVM,
inside the controller, so give `resources` room for a few at once. `featureGates` switches the operator's gates;
`PartialRestart` restarts only the executors when only their settings change. `DefaultTimeToLive` is refused: it
deletes finished SparkApplications, which KubeVela puts back and so runs again.

Already running the operator, from a `helm install` or your own Argo CD Application or Flux HelmRelease?
[Already running spark-operator?](/addons/catalog/spark-operator/already-running) has what the addon does with it,
what it refuses, and how to hand it over. Before anything installs, the addon also checks every cluster it goes to for
a Spark operator under another release, the old `spark-kubernetes-operator` addon's included, and refuses to install
beside one: two operators would submit every SparkApplication twice. The step's message names the Deployment, and
`vela status addon-spark-operator -n vela-system` shows it.

### What disabling leaves

Disabling removes the controller, the webhook and the definitions, and leaves, on each cluster:

- the CRDs, and every SparkApplication, ScheduledSparkApplication and SparkConnect with them;
- the driver and executor pods of a run still going, which belong to their SparkApplication and keep running with no
  operator to follow them, so let runs finish, or delete them, first;
- the `spark-operator` namespace;
- the `service-account` components' accounts and Roles, which belong to your Applications.

To clear the CRDs, once nothing of yours uses them (this deletes every Spark run and server in the cluster):

```shell
kubectl delete crd sparkapplications.sparkoperator.k8s.io scheduledsparkapplications.sparkoperator.k8s.io sparkconnects.sparkoperator.k8s.io
kubectl delete namespace spark-operator
```

## Running Spark

Each namespace that runs Spark needs a `spark/v1alpha1/service-account` component: the driver runs as it, and it
holds the Role the driver needs to start its executors there, nothing more. Then a `spark/v1alpha1/application` is a
run:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: batch
  namespace: spark-jobs
spec:
  components:
    - name: spark
      type: spark/v1alpha1/service-account
    - name: spark-pi
      type: spark/v1alpha1/application
      dependsOn: ["spark"]
      properties:
        mainClass: org.apache.spark.examples.SparkPi
        mainApplicationFile: local:///opt/spark/examples/jars/spark-examples.jar
        arguments: ["1000"]
        executor:
          instances: 2
```

The image defaults to `apache/spark:4.2.1`, the Spark the operator itself runs. Every driver and executor runs as that
image's own non-root user, with nothing beyond it.

The component is healthy unless the run fails: waiting, running and finished are all a run doing its job. Its message
says where the run is, such as `Submitted`, `Running: 2 executors`, `Completed at 2026-12-13T10:05:12Z`, or `Failed:`
and Spark's reason. Its details name the driver pod and the Spark UI's service and port; to look at the UI while the
run goes:

```shell
kubectl port-forward -n spark-jobs svc/spark-pi-ui-svc 4040
```

### A run runs again when it changes

The operator runs a SparkApplication again whenever its spec changes, so editing the component, its arguments say,
runs the job again with the change. KubeVela applying an unchanged spec does nothing.

KubeVela also keeps what it applied: **a SparkApplication deleted by hand is put back, and runs again**. That is why
the component never sets a time to live, and why the addon refuses `DefaultTimeToLive`. Where a team cleans finished
runs up by hand, an `apply-once` policy stops KubeVela putting them back:

```yaml
  policies:
    - name: runs-once
      type: apply-once
      properties:
        enable: true
        rules:
          - selector:
              componentTypes: ["spark/v1alpha1/application"]
            strategy:
              path: ["*"]
```

### Credentials and data

The definitions never take a credential's value. An environment variable reads a key of a Secret in the namespace,
and a volume mounts a Secret by name, so nothing secret reaches the Application, its revisions or the ResourceTracker
that records what KubeVela applied. For data in S3 or anything speaking its API, such as the
[seaweedfs](/addons/catalog/seaweedfs/guide) addon's buckets, Spark's `s3a` reads the AWS variables:

```shell
kubectl create secret generic s3 -n spark-jobs --from-literal=access-key=... --from-literal=secret-key=...
```

```yaml
    - name: etl
      type: spark/v1alpha1/application
      properties:
        type: Python
        mainApplicationFile: local:///opt/app/etl.py
        volumes:
          - name: app
            mountPath: /opt/app
            from:
              configMap: etl-script
        hadoopConf:
          fs.s3a.endpoint: http://seaweedfs-s3.storage:8333
          fs.s3a.path.style.access: "true"
        driver:
          env:
            - name: AWS_ACCESS_KEY_ID
              secret: {name: s3, key: access-key}
            - name: AWS_SECRET_ACCESS_KEY
              secret: {name: s3, key: secret-key}
        executor:
          env:
            - name: AWS_ACCESS_KEY_ID
              secret: {name: s3, key: access-key}
            - name: AWS_SECRET_ACCESS_KEY
              secret: {name: s3, key: secret-key}
```

The `apache/spark:4.2.1` image doesn't carry the `hadoop-aws` jar `s3a` needs: add it through `deps.packages`
(`org.apache.hadoop:hadoop-aws` at the image's Hadoop version), or build an image with it.

### Volumes and the claims a run makes

A volume mounts a Secret, a ConfigMap, a PersistentVolumeClaim or an empty directory, on the driver, the executors or
both (`mountOn`). `from: persistentVolumeClaim` names a claim that is already there, or that another component makes;
`from: newClaim` makes one, rendered beside the SparkApplication and applied with it. Here a run writes its training
set onto a claim it makes, for a later component to read:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: prep
  namespace: spark-jobs
spec:
  components:
    - name: spark
      type: spark/v1alpha1/service-account
    - name: prep-data
      type: spark/v1alpha1/application
      dependsOn: ["spark"]
      properties:
        type: Python
        mainApplicationFile: local:///opt/app/prep.py
        volumes:
          - name: code
            mountPath: /opt/app
            from:
              configMap: prep-script
          - name: data
            mountPath: /data
            from:
              newClaim:
                name: training-data
                size: 10Gi
```

A [Ray job](/addons/catalog/kuberay/guide#volumes) reading it names it with `claim: training-data`; another Spark run
with `from: persistentVolumeClaim: training-data`. Only one component makes a claim, and two volumes of one component
making the same claim are refused.

The claim goes with the component: removing it, or deleting the Application, deletes the claim and its data. A
`scheduled-application` makes its claim once, for every run to mount. Kubernetes refuses any change to a claim once it
is made but a larger `size`, on a StorageClass that allows expansion, so a different `accessMode` or `storageClass`
needs a claim of a new name. `ReadWriteOnce`, the default, mounts on one node: executors spread over several need
`accessMode: ReadWriteMany`, from a StorageClass that provides it.

To keep the data after the Application, keep the claim with a `garbage-collect` rule, and mount it with
`persistentVolumeClaim` from then on:

```yaml
  policies:
    - name: keep-training-data
      type: garbage-collect
      properties:
        rules:
          - selector:
              resourceTypes: ["PersistentVolumeClaim"]
              resourceNames: ["training-data"]
            strategy: never
```

### What the definitions leave out

The definitions take typed fields only. There is no pod template, no sidecars or init containers, no host network
and no `hostPath` volumes, and `sparkConf` refuses the keys the operator sets itself, such as
`spark.kubernetes.namespace` and `spark.kubernetes.authenticate.*`: those are what turn a Spark job into any pod in any
namespace, which GHSA-3wmx-6347-72vv was about. A job that needs one of them is one for the platform team's own
manifests.

## Scheduled runs

A `spark/v1alpha1/scheduled-application` takes the same fields under `template`, and a `schedule`, as cron or
`@every 10m`. Each run is a SparkApplication of its own, named for the schedule and a timestamp; the last
`successfulRunHistoryLimit` and `failedRunHistoryLimit` of each are kept. `concurrencyPolicy: Forbid` skips a run
while the last one still goes. The component is healthy once the operator has accepted the schedule, and its message
gives the next run and how the last one went, such as `Next run at 2026-12-14T02:00:00Z; last run nightly-pi-1765591200
failed`: a failed run is the run's own, and doesn't make the schedule unhealthy.

## Spark Connect

A `spark/v1alpha1/connect` component keeps a [Spark Connect](https://spark.apache.org/docs/latest/spark-connect-overview.html)
server up, with its executors. Once it is ready, its message and details give the address clients connect to, such as
`sc://notebook-server.analytics.svc:15002`:

```python
from pyspark.sql import SparkSession
spark = SparkSession.builder.remote("sc://notebook-server.analytics.svc:15002").getOrCreate()
```

The operator makes the server's pod once: to apply a change to the server's settings, delete its pod.

## Waiting for a run in a workflow

A run is healthy while it goes, so an Application's workflow moves on as soon as it is applied. Where a later step
needs its output, the `spark/v1alpha1/wait` step holds the workflow until the SparkApplication completes, and fails it,
with Spark's reason, if it fails:

```yaml
  workflow:
    steps:
      - name: etl
        type: apply-component
        properties:
          component: etl
      - name: wait-for-etl
        type: spark/v1alpha1/wait
        timeout: 2h
        properties:
          application: etl
      - name: report
        type: apply-component
        properties:
          component: report
```

Give the step a `timeout` longer than the run can take.

## Queueing with Kueue

[Kueue](/addons/catalog/kueue/guide) admits SparkApplications through its `sparkoperator.k8s.io/sparkapplication`
integration, alpha in Kueue and behind its `SparkApplicationIntegration` feature gate, so the kueue addon needs both:

```shell
vela addon enable kueue 'integrations=[batch/job,sparkoperator.k8s.io/sparkapplication]' 'featureGates={"SparkApplicationIntegration":true}'
```

Then the kueue addon's `kueue/v1alpha1/queued` trait puts an application in a LocalQueue, and Kueue holds it,
suspended, until the queue's quota covers the driver and every executor. While it waits, its message is
`Suspended: waiting in a queue`. The component never sets the SparkApplication's `suspend` or its pod-wide
`nodeSelector`, which Kueue writes, so KubeVela's applies never undo Kueue's. Kueue refuses an application with
`dynamicAllocation`.

## Gang scheduling with Volcano

A run needs its driver and executors together: a driver holding a node while its executors wait for room is the worst
of both. [Volcano](/addons/catalog/volcano/guide) schedules a run's pods as a gang, all of them or none.

```shell
vela addon enable spark-operator gangScheduling=volcano
```

This enables the volcano addon 2.0.0 or later first, and makes Volcano every application's scheduler: the operator
makes a PodGroup for each run. An application picks its Volcano queue and priority with `volcano`:

```yaml
      properties:
        volcano:
          queue: analytics
```

Kueue or Volcano? Kueue decides when a run may start, against a quota; Volcano decides where its pods go, all at once.

## GPUs

`driver.gpu` and `executor.gpu` ask for GPUs per pod, as `nvidia.com/gpu` unless `name` says another vendor's. Spark
schedules tasks on them once its GPU discovery is set through `sparkConf` (`spark.executor.resource.gpu.amount` and a
discovery script); the RAPIDS plugin goes in `deps`. The GPUs can come from the
[nvidia-gpu-operator](/addons/catalog/nvidia-gpu-operator/guide) addon or a cloud's own device plugin.

## Moving from spark-kubernetes-operator

The older experimental `spark-kubernetes-operator` addon installs the GoogleCloudPlatform operator this one replaces.
[Moving from spark-kubernetes-operator](/addons/catalog/spark-operator/moving-from-spark-kubernetes-operator) maps
its parameters and its `spark-workload` component onto this addon's, and gives the order to move in.
