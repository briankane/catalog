---
title: Flink Kubernetes Operator
---

The flink-kubernetes-operator addon installs the [Apache Flink Kubernetes Operator](https://nightlies.apache.org/flink/flink-kubernetes-operator-docs-stable/)
from Apache's own Helm chart. The operator runs Flink clusters from `FlinkDeployment` resources: an application
cluster for one streaming or batch job, or a session cluster that many jobs are submitted to. It upgrades a job by
its savepoints, restarts it from its checkpoints when it fails, and reports where it is in a status of its own.

The addon's definitions are the `v1alpha1` API line of the `flink` crate, so an Application names each one in full, as
`flink/v1alpha1/deployment`; the installed definition is `flink-v1alpha1-deployment`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/flink-kubernetes-operator/):

- [`flink/v1alpha1/deployment`](/addons/catalog/flink-kubernetes-operator/definitions/flink-v1alpha1-deployment), a
  component: a Flink cluster, running one job or taking session jobs.
- [`flink/v1alpha1/session-job`](/addons/catalog/flink-kubernetes-operator/definitions/flink-v1alpha1-session-job), a
  component: a job submitted to a session cluster.
- [`flink/v1alpha1/snapshot`](/addons/catalog/flink-kubernetes-operator/definitions/flink-v1alpha1-snapshot), a
  workflow step: a savepoint or checkpoint, taken now, waited for.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable flink-kubernetes-operator
```

This installs the operator `1.16.1` into `flink-operator`, on every cluster, or the ones `clusters` names, so each
cluster runs an operator of its own. Check it is running:

```shell
vela status addon-flink-kubernetes-operator -n vela-system
```

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later, KubeVela's own floor. `chartInstall=false`
installs the definitions alone, beside an operator, 1.13 or later, you already run another way.

`version` takes an exact operator version, `1.13.0` or later, and the operator's image runs at the same tag. Apache
publishes each release's chart in a repository of its own, so a range is refused: the addon installs from
`https://archive.apache.org/dist/flink/flink-kubernetes-operator-<version>/`, where Apache keeps every release.
`chart.repoURL` takes a mirror. An upgrade to a later version is allowed; going back is refused, as the older CRDs
would drop fields the operator has written.

### The admission webhook and cert-manager

The operator's webhook checks each `FlinkDeployment`, `FlinkSessionJob` and `FlinkStateSnapshot` as it is applied, so
a spec it can't run, such as a Flink version it no longer supports, is refused there and then, and the Application
says why. Its certificate comes from cert-manager, so with `createWebhook`, the default, the addon needs the
cert-manager addon 3.0.0 or later, and enables it when it's missing. `createWebhook=false` leaves both out: a bad spec
then only shows up as an error on the resource once the operator reconciles it.

### CRDs

The chart keeps its CRDs in `crds/`, which Helm never upgrades, and two of them pass 500 KiB. So the chart installs
without them, and a Job ahead of it applies them from the operator's release tag on GitHub, with server-side apply,
on every install and upgrade. Each cluster needs to reach `raw.githubusercontent.com`, or a mirror with the same
layout named in `crdsURL`.

Disabling the addon leaves the CRDs on every installer, and every Flink resource in them, so running Flink clusters
keep running with nothing to reconcile them. See [Disabling](#disabling).

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later; `installWith=argo`
writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the experimental registry, and
the addon enables either dependency when it is missing; an older one already enabled is refused. The addon waits until
Flux or Argo CD has the chart running before it reports healthy.

```shell
vela addon enable flink-kubernetes-operator installWith=flux
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/flink-kubernetes-operator/parameters)
page. A parameter left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with
no parameter, the hidden `values` parameter passes
[chart values](https://github.com/apache/flink-kubernetes-operator/blob/release-1.16.1/helm/flink-kubernetes-operator/values.yaml)
as they are, the operator's own configuration under `defaultConfiguration` among them. They override what the
parameters set. Nothing checks them, so use it at your own risk.

`watchNamespaces` narrows the operator, and its webhook, to the namespaces it names. `replicas` above 1 runs more than
one operator, which elect a leader through a Lease, and roll over one at a time. `monitoring` serves the operator's
metrics through a PodMonitor the [prometheus addon](/addons/catalog/prometheus/) picks up; each Flink cluster serves
its own with `monitoring` on its `deployment`.

Already running the operator, from a `helm install`, your own Argo CD Application or a Flux HelmRelease?
[Already running flink-kubernetes-operator?](/addons/catalog/flink-kubernetes-operator/already-running) has what the
addon does with it, what it refuses, and how to hand it over. Two releases of the chart can't share a cluster, since
its ClusterRole and webhook names don't take the release's.

## Running a job

A `deployment` is a Flink cluster. With a `job`, it is an application cluster running that job, and goes when the job
does. This runs the state machine example that ships in the `flink:1.20` image:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: fraud
  namespace: streaming
spec:
  components:
    - name: fraud-detector
      type: flink/v1alpha1/deployment
      properties:
        job:
          jarURI: local:///opt/flink/examples/streaming/StateMachineExample.jar
          parallelism: 2
        jobManager:
          cpu: 0.5
        taskManager:
          cpu: 0.5
          slots: 2
```

The component is healthy while the job runs, and says so with its parallelism and Flink version; it turns unhealthy
with the operator's message when the job fails. Its status details name the job's id, its state, the last savepoint
and the cluster's REST address, `fraud-detector-rest.streaming.svc:8081`, which serves Flink's web UI:

```shell
kubectl -n streaming port-forward svc/fraud-detector-rest 8081
```

Each `deployment` brings its own service account, `<component>-flink`, with what a JobManager needs in its namespace:
the operator's chart only makes one in its own namespace. So whoever applies the Application needs those rights too.
`serviceAccount` names one of your own instead.

### Upgrades and state

A change to a running job reaches it by its `upgradeMode`. `stateless`, the default, starts it again empty.
`savepoint` has the operator take a savepoint, then start the new job from it, and needs `savepointsDir` and
`checkpoints.dir`; `last-state` starts from the latest checkpoint, and needs `checkpoints.dir` and
`highAvailability`. Both directories must be somewhere every JobManager and TaskManager can reach: an object
store, or a volume they all mount. A [`snapshot`](/addons/catalog/flink-kubernetes-operator/definitions/flink-v1alpha1-snapshot) step takes a
savepoint whenever the workflow says, to start a later job from with `job.initialSavepointPath`.

`job.state: suspended` stops the job, and its cluster, keeping its state as `upgradeMode` keeps it; `running` starts
it again.

### Session clusters

`mode: session` starts a cluster with no job of its own, and
[`session-job`](/addons/catalog/flink-kubernetes-operator/definitions/flink-v1alpha1-session-job) components submit
jobs to it, each from a jar the operator fetches over HTTP or from an object store. Jobs share the cluster's
TaskManagers, so a small job starts in seconds.

### Scheduling

[Kueue](/addons/catalog/kueue/) has no Flink integration, so a Kueue queue has nothing to admit: don't put a
`kueue/v1alpha1/queued` trait on a `deployment`. With the [volcano addon](/addons/catalog/volcano/), `volcanoQueue` has
Volcano schedule the JobManager and TaskManager pods in a queue, each pod on its own. That's queue fairness, not gang
scheduling: a job's pods can start some at a time.

## Upgrading from 1.4.0

1.4.0 installed the operator through the fluxcd addon. 2.0.0 takes its release over in place with
`migration.enabled=true`, and also needs cert-manager 3.0.0 or later. See
[Upgrading](/addons/catalog/flink-kubernetes-operator/upgrading#upgrading-from-140).

## Disabling

```shell
vela addon disable flink-kubernetes-operator
```

On every installer this removes the operator and its webhook, and leaves the CRDs and every Flink resource in them.
Running Flink clusters keep running, with nothing to reconcile, suspend or upgrade them. Deleting a `FlinkDeployment`
then waits for good on the operator's finalizer: delete the Applications that run Flink first, while the operator is
there, or, once it has gone, let a resource go by hand:

```shell
kubectl -n streaming patch flinkdeployment fraud-detector --type=merge -p '{"metadata":{"finalizers":null}}'
```

That leaves the cluster's own Deployments and Services, which the `FlinkDeployment` owns, for Kubernetes to delete
with it.

What else stays, on each cluster:

- The webhook's certificate Secret, `webhook-server-cert` in the operator's namespace: cert-manager leaves what it
  issues. `kubectl -n flink-operator delete secret webhook-server-cert`.
- The job Role and RoleBinding, `flink` and `flink-role-binding`, in a namespace the chart had stopped writing them
  to: the operator's own once `watchNamespaces` is set, or after an upgrade from 1.4.0, whose chart wrote them there.
  The chart tells Helm to keep them when it drops them.
  `kubectl -n flink-operator delete role flink && kubectl -n flink-operator delete rolebinding flink-role-binding`.
- The CRDs, when nothing uses them any more:
  `kubectl delete crd flinkdeployments.flink.apache.org flinksessionjobs.flink.apache.org flinkstatesnapshots.flink.apache.org flinkbluegreendeployments.flink.apache.org`.
