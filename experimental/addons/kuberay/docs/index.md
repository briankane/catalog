---
title: KubeRay
---

The kuberay addon installs [KubeRay](https://docs.ray.io/en/latest/cluster/kubernetes/index.html), the operator that
runs [Ray](https://www.ray.io) on Kubernetes. Ray is a Python framework for scaling work out across machines: data
processing, training and tuning with Ray Train and Ray Tune, batch inference, and model serving with Ray Serve. KubeRay
runs Ray clusters as pods, a head and groups of workers, and starts, scales, upgrades and stops them.

The addon's definitions cover the three ways people use Ray:

- `kuberay/v1alpha1/ray-cluster`, a long-running Ray cluster, to submit jobs to or connect a Ray client to;
- `kuberay/v1alpha1/ray-job`, a batch job on a Ray cluster made for it and deleted when it finishes;
- `kuberay/v1alpha1/ray-service`, Ray Serve applications, upgraded with no downtime;
- `kuberay/v1alpha1/wait`, a workflow step that waits for a job to finish, so later steps run on its results.

They are the `v1alpha1` API line of the `kuberay` crate, so an Application names each one in full, as
`kuberay/v1alpha1/ray-job`; the installed definition is `kuberay-v1alpha1-ray-job`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/kuberay/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kuberay
```

This installs the KubeRay operator `1.8.0` from its chart at `https://ray-project.github.io/kuberay-helm` into
`ray-system`, on every cluster, or the ones `clusters` names. Ray clusters only run where the operator does, so on a
fleet where some clusters have the GPUs, name those:

```shell
vela addon enable kuberay --clusters=gpu-west,gpu-east
```

Check it is running:

```shell
vela status addon-kuberay -n vela-system
```

The addon needs KubeVela 1.12 or later. KubeRay publishes no Kubernetes support matrix, so the addon asks for
KubeVela's own floor, Kubernetes 1.33.

`version` takes an exact KubeRay version, `1.7.0` or later within 1.x. A range is refused on every installer, since the
addon applies the CRDs of one release. Upgrades go forward only, minors skipped included; going back is refused before
anything changes, as the older CRDs would drop fields live Ray clusters use.

### CRDs

KubeRay's four CRDs (RayCluster, RayJob, RayService and RayCronJob) are 4.3 MB together, too big for Helm to keep in a
release or for a client-side apply. The addon applies them from the release's tag on GitHub, server-side, with a Job of
its own, before the chart installs; the chart installs none, on every installer. An upgrade applies the new release's
CRDs first, which is the `kubectl replace` step KubeRay's upgrade guide asks for, done for you. `crdsURL` points the Job
at a mirror of `raw.githubusercontent.com`.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later;
`installWith=argo` writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the
experimental registry, and the addon enables either dependency when it is missing; an older one already enabled is
refused. The CRDs come from the addon's Job on these installers too, and the release keeps its name and namespace
whichever installer you pick, so switching adopts the running release.

```shell
vela addon enable kuberay installWith=flux
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/kuberay/parameters) page. A
parameter left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no
parameter, the hidden `values` parameter passes
[chart values](https://github.com/kuberay-project/kuberay/blob/v1.8.0/helm-chart/kuberay-operator/values.yaml) as they
are, such as `reconcileConcurrency`, `configuration.defaultContainerEnvs` (environment on every Ray container in the
cluster) or `env` (the operator's own switches). They override what the parameters set. Nothing checks them, so use it
at your own risk.

To change a parameter on an installed addon, use `vela addon upgrade kuberay batchScheduler=volcano`, which keeps the
rest as they were enabled. `vela addon enable` with parameters replaces them all, so anything you leave out goes back
to its default.

- `batchScheduler` hands Ray pods to a batch scheduler, so each Ray cluster starts whole or not at all: `volcano`
  enables the volcano addon 2.0.0 or later first; `yunikorn`, `kai-scheduler` and `scheduler-plugins` must already run
  on the cluster. A change restarts the operator, which sets the scheduler up as it starts. [Kueue](#queueing-with-kueue)
  needs none of this.
- `webhooks` turns on KubeRay's admission webhooks, which refuse a Ray cluster, job or service with a bad spec when it is
  applied rather than in its status later. They need a certificate, so this enables the cert-manager addon 3.0.0 or
  later first. KubeRay 1.8 or later; not with `watchNamespaces`.
- `featureGates` turns KubeRay's feature gates on or off over the chart's own, gate by gate: `RayCronJob: true` turns on
  RayCronJobs, and the rest stay as the chart sets them. A gate the version doesn't know is refused, as the operator
  would not start.
- `watchNamespaces` narrows the operator to those namespaces, with Roles there instead of ClusterRoles.
- `replicas` above one runs standby operators, one leading at a time.

Already running KubeRay, from a `helm install` or your own Argo CD Application or Flux HelmRelease?
[Already running kuberay?](/addons/catalog/kuberay/already-running) has what the addon does with it, what it refuses,
and how to hand it over. Upstream's own `helm install kuberay-operator` goes to the `default` namespace under the
addon's release name, so enabling with `namespace=default` takes it over in place. Before installing anything, the
addon also refuses any other KubeRay operator on a target cluster, from another release or from upstream's kustomize,
since two operators would reconcile every Ray cluster twice; the refusal names it, in the addon's workflow and in
`vela status addon-kuberay -n vela-system`.

### What disabling leaves

Disabling removes the operator and the definitions, and leaves, on each cluster:

- the CRDs, and every RayCluster, RayJob and RayService with them, **with their pods still running**, still holding
  their CPUs and GPUs, with nothing to scale, heal or stop them;
- the `ray-system` namespace;
- with `webhooks`, the Secret cert-manager issued for them, in `ray-system`.

So delete the Applications that run Ray first, wait for their pods to go, then disable. To clear the rest, once nothing
of yours depends on them:

```shell
kubectl delete crd rayclusters.ray.io rayjobs.ray.io rayservices.ray.io raycronjobs.ray.io
kubectl delete namespace ray-system
```

## A Ray cluster

A `kuberay/v1alpha1/ray-cluster` component is a Ray cluster that stays up: a head, which runs Ray's scheduler, the
dashboard and the job server, and groups of workers, each of one size. This one has a head and up to four 1 CPU workers,
which Ray's autoscaler starts as tasks wait for them and stops when they sit idle:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: ray-lab
  namespace: ray
spec:
  components:
    - name: lab
      type: kuberay/v1alpha1/ray-cluster
      properties:
        head:
          cpu: "1"
          memory: 2Gi
        workerGroups:
          - name: cpu
            replicas: 1
            maxReplicas: 4
            cpu: "1"
            memory: 1Gi
        autoscaling: {}
```

The component is healthy once the head and every worker are ready. Its message counts what is up, such as
`Ready: 2 workers (0 to 4), 3 CPU`, and its details name the head's Service and the dashboard on it.

### Reaching the dashboard

The head's Service is `<component>-head-svc`, with the dashboard on 8265, the Ray client on 10001 and Serve on 8000. The
dashboard has no sign-in of its own, and can stop jobs and run code, so the addon doesn't expose it: reach it with a port
forward.

```shell
kubectl port-forward -n ray svc/lab-head-svc 8265:8265
```

Ray 2.61 turns token auth on, and `auth: token`, the default, keeps it on: KubeRay makes a token for each cluster, in a
Secret named for it, and the dashboard's API, job submission and the client ask for it. The token never passes through
the Application. To submit a job from your machine through the port forward:

```shell
export RAY_AUTH_TOKEN=$(kubectl get secret -n ray lab -o jsonpath='{.data.auth_token}' | base64 -d)
ray job submit --address http://127.0.0.1:8265 -- python -c "import ray; print(ray.cluster_resources())"
```

A `ray-job` or `ray-service` names its cluster as it makes it, such as `hello-x7k2p`, so its Secret has a name nobody
knows ahead of time. `authSecret` names a Secret of your own instead, with the token under the key `auth_token`, and
every cluster that names it takes that token; that's what lets a [pod monitor](#metrics) scrape them. Make the Secret
before the Application, as KubeRay makes none when one is named:

```shell
kubectl create secret generic ray-token -n ray --from-literal=auth_token=$(openssl rand -hex 32)
```

`auth: disabled` turns it off, for a Ray older than 2.52 or a tool that can't send a token; anyone who reaches the
head's Service can then run code on the cluster. `authSecret` with `auth: disabled` is refused, as there is no token to
hold.

### Autoscaling and KubeVela's re-applies

With `autoscaling`, Ray's autoscaler sets each worker group's `replicas` as it scales. KubeVela applies a RayCluster as a
JSON merge patch, which puts the whole `workerGroupSpecs` list back as the component renders it, so its next apply, at
the next state keep or a change to the Application, scales the groups back to their `replicas`. The same goes for
Kueue, when it admits a cluster through a flavour with node labels: it writes a `nodeSelector` into the pod templates,
which an apply takes back out, and Kueue then refuses the change.

The cost of the fix is that KubeVela stops keeping the worker groups as you wrote them between spec changes. It's an
`apply-once` policy on the list:

```yaml
  policies:
    - name: ray-workers-once
      type: apply-once
      properties:
        enable: true
        rules:
          - selector:
              componentNames: ["lab"]
            strategy:
              affect: onStateKeep
              path: ["spec.workerGroupSpecs"]
```

With it, the autoscaler's and Kueue's changes stay. A change to the component's spec still puts the rendered list back
once, as it should, and the autoscaler takes over again from there. A `ray-job` or `ray-service` needs none of this:
KubeRay makes their RayClusters, and the autoscaler writes those, not anything KubeVela applies.

### GPUs

A worker group's `gpu` asks for that many `nvidia.com/gpu` per worker, which Ray counts as the worker's GPUs. GPU nodes
usually carry a taint, so the group tolerates it, and a `-gpu` image brings CUDA:

```yaml
        image: rayproject/ray:2.61.0-gpu
        workerGroups:
          - name: gpu
            replicas: 1
            gpu: 1
            cpu: "4"
            memory: 16Gi
            tolerations:
              - key: nvidia.com/gpu
                operator: Exists
                effect: NoSchedule
```

The [nvidia-gpu-operator](/addons/catalog/nvidia-gpu-operator/guide) addon makes `nvidia.com/gpu` schedulable on
clusters that don't bring their own device plugin. `gpuResource` names another device, such as `amd.com/gpu`, and
`extraResources` asks for more, such as [HAMi](/addons/catalog/hami/guide)'s `nvidia.com/gpumem` for a slice of a GPU.
To see a node's GPU errors (NVIDIA XID events) on the Ray clusters that run there, turn on KubeRay's node event
forwarder through `values`: `nodeEventForwarder.enabled: true` and `featureGates: {RayNodeEventForwarder: true}`.

### Volumes

Each of `volumes` is mounted on the head and every worker, from a ConfigMap, a Secret or a PersistentVolumeClaim.
`claim` names a claim that is already there, or that another component makes. `newClaim` makes one: the component
renders the PersistentVolumeClaim beside its Ray resource, and KubeVela applies the two together.

Here a job trains a model and leaves it on a claim it makes, and a RayService serves it from there, naming the same
claim. The workflow waits for the job before it starts the service:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: ray-models
  namespace: ray
spec:
  components:
    - name: train
      type: kuberay/v1alpha1/ray-job
      properties:
        entrypoint: python train.py --out /models
        runtimeEnv:
          workingDir: https://github.com/example/jobs/archive/main.zip
        cluster:
          volumes:
            - name: models
              mountPath: /models
              newClaim:
                name: models
                size: 10Gi
    - name: predict
      type: kuberay/v1alpha1/ray-service
      properties:
        applications:
          - name: predict
            importPath: serve_model:app
            runtimeEnv:
              workingDir: https://github.com/example/jobs/archive/main.zip
        cluster:
          volumes:
            - name: models
              mountPath: /models
              readOnly: true
              claim: models
  workflow:
    steps:
      - name: train
        type: apply-component
        properties:
          component: train
      - name: wait-for-training
        type: kuberay/v1alpha1/wait
        timeout: 1h
        properties:
          name: train
      - name: predict
        type: apply-component
        properties:
          component: predict
```

A few things about a claim the component makes:

- **One component makes it.** Every other component that mounts it names it with `claim`. Make it in the one the
  workflow applies first, usually the one that writes to it. Two volumes of one component making the same claim are
  refused.
- **It goes with the component.** Removing the component, or deleting the Application, deletes the claim and the data
  on it. A `ray-job` that shuts its cluster down after the job keeps the claim, as the claim belongs to the component,
  not to the cluster.
- **Only the size can change.** Kubernetes refuses any other change to a claim once it is made, and lets it grow only
  on a StorageClass that allows expansion. A different `accessMode` or `storageClass` needs a claim of a new name.
- **`ReadWriteOnce`, the default, mounts on one node.** A cluster whose pods land on several nodes needs
  `accessMode: ReadWriteMany`, from a StorageClass that provides it, such as one backed by NFS or a cloud file store.

To keep the data after the Application, keep the claim with a `garbage-collect` rule, and mount it with `claim` from
then on:

```yaml
  policies:
    - name: keep-models
      type: garbage-collect
      properties:
        rules:
          - selector:
              resourceTypes: ["PersistentVolumeClaim"]
              resourceNames: ["models"]
            strategy: never
```

## Batch jobs

A `kuberay/v1alpha1/ray-job` component is one run of a Ray program: KubeRay starts a cluster for it, submits the
`entrypoint`, and by default deletes the cluster once the job finishes, freeing its pods and GPUs. The job's `cluster`
takes the same settings as a `ray-cluster`.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: ray-batch
  namespace: ray
spec:
  components:
    - name: hello
      type: kuberay/v1alpha1/ray-job
      properties:
        entrypoint: python -c "import ray; ray.init(); print(ray.cluster_resources())"
        cluster:
          workerGroups:
            - name: cpu
              cpu: "1"
              memory: 1Gi
```

The component is healthy unless the job fails: starting its cluster, waiting in a queue, running and finished are all a
job doing its job. Its message says which, such as `Running (job RUNNING) on hello-x7k2p` or `Succeeded (job hello-8hx2n)`,
or `Failed:` and Ray's reason. `runtimeEnv` brings the job's code and packages: `workingDir` a zip of your code by URL,
`pip` the packages to install on every node.

### One run per component

A finished RayJob stays, with its status, until it is deleted, and KubeVela applying it again changes nothing, so it
never runs twice by itself. To run again, delete the RayJob, and KubeVela makes it again at its next state keep:

```shell
kubectl delete rayjob -n ray hello
```

Or rename the component, which is a new RayJob; the old one goes when the Application stops listing it.

### Waiting for a job in a workflow

The job is healthy while it runs, so an Application's workflow moves on as soon as it is applied. Where a later step
needs the job's results, the `kuberay/v1alpha1/wait` step holds the workflow until the RayJob succeeds, and fails it if
the job fails. The step's `result` carries the job's id, message and dashboard URL to later steps:

```yaml
  workflow:
    steps:
      - name: run
        type: apply-component
        properties:
          component: hello
      - name: wait-for-hello
        type: kuberay/v1alpha1/wait
        timeout: 1h
        properties:
          name: hello
        outputs:
          - name: hello-job
            valueFrom: result.jobId
```

Give the step a `timeout` longer than the job can take.

## Serving with Ray Serve

A `kuberay/v1alpha1/ray-service` component runs Ray Serve applications on a cluster of their own. When the cluster's
settings change, KubeRay starts a new cluster, waits for it to serve, then moves traffic over and deletes the old one,
so a change to the image or the workers drops no requests. A change to an application alone is applied in place.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: fruit
  namespace: ray
spec:
  components:
    - name: fruit
      type: kuberay/v1alpha1/ray-service
      properties:
        applications:
          - name: fruit_app
            importPath: fruit.deployment_graph
            routePrefix: /fruit
            runtimeEnv:
              workingDir: https://github.com/ray-project/test_dag/archive/e58e12a051b484b3ce5988685a91d4d0dbc4c1c2.zip
            deployments:
              - name: MangoStand
                user_config:
                  price: 3
                ray_actor_options:
                  num_cpus: 0.1
              - name: OrangeStand
                user_config:
                  price: 2
                ray_actor_options:
                  num_cpus: 0.1
              - name: PearStand
                user_config:
                  price: 1
                ray_actor_options:
                  num_cpus: 0.1
              - name: FruitMarket
                ray_actor_options:
                  num_cpus: 0.1
        cluster:
          workerGroups:
            - name: cpu
              cpu: "1"
              memory: 2Gi
```

Serve answers on the `<component>-serve-svc` Service, port 8000, at each application's route:

```shell
kubectl port-forward -n ray svc/fruit-serve-svc 8000:8000
curl -X POST -H 'Content-Type: application/json' localhost:8000/fruit/ -d '["MANGO", 2]'
```

The component is healthy while Serve has endpoints up. Its message counts them, such as `Serving 1 application on 1
endpoint`, and says when an upgrade is rolling; when something fails, it names the application and Ray's message.

## Queueing with Kueue

[Kueue](/addons/catalog/kueue/guide) queues Ray workloads out of the box: put a `ray-job`, `ray-cluster` or
`ray-service` in a LocalQueue with the kueue addon's `kueue/v1alpha1/queued` trait, and Kueue holds it, suspended, until
the queue's quota covers its whole cluster, then lets it start.

```yaml
    - name: hello
      type: kuberay/v1alpha1/ray-job
      properties:
        entrypoint: python -c "import ray; ray.init(); print(ray.cluster_resources())"
      traits:
        - type: kueue/v1alpha1/queued
          properties:
            queue: ray
```

While it waits, the job's message is `Suspended (waiting in a queue?)`. Kueue runs a RayJob only when it shuts its
cluster down after the job, which `shutdownAfterJobFinishes` does by default. The definitions never set the `suspend`
field Kueue writes, so the two never fight; a `ray-cluster` under Kueue with node labels on its flavour needs the
[apply-once policy](#autoscaling-and-kubevelas-re-applies) above. Kueue counts a workload of up to 17 worker groups.

## Gang scheduling with Volcano

A Ray cluster half started holds its CPUs and GPUs while it waits for the rest. [Volcano](/addons/catalog/volcano/guide)
schedules a cluster's pods as a gang, all of them or none:

```shell
vela addon enable kuberay batchScheduler=volcano
```

This enables the volcano addon 2.0.0 or later first, and restarts the operator with Volcano as its scheduler. Every Ray
cluster then gets a PodGroup from KubeRay, and Volcano starts none of its pods until all of them fit. `volcanoQueue` on
a cluster puts it in a Volcano queue of a team's own.

Kueue or Volcano? Kueue decides when a cluster may start, against a quota; Volcano decides where its pods go, all at
once. Use Kueue to share a cluster fairly between teams; add Volcano when partly started clusters waste GPUs.

## Metrics

`monitoring=true` adds a ServiceMonitor for the operator's own metrics, which the
[prometheus](/addons/catalog/prometheus/guide) addon's Prometheus picks up. Ray's metrics come from the Ray pods: every
pod serves them on its `metrics` port, 8080, and the head also on `as-metrics`, 44217 (the autoscaler's), and
`dash-metrics`, 44227 (the dashboard's), which the definitions name on the head's container. KubeRay's Grafana
dashboards read all three: Node Count and the autoscaler panels come from the head's two.

Under `auth: token`, the default, Ray asks for the token on these ports too, and answers a scrape without it with 401.
So name the token's Secret with `authSecret`, as in [Reaching the dashboard](#reaching-the-dashboard), and have
Prometheus send it. The prometheus addon's
[`pod-monitor`](/addons/catalog/prometheus/definitions/prometheus-v1alpha1-pod-monitor) trait scrapes the component's
pods, which the definitions label for it, the pods of a cluster a job or service makes included. It scrapes one port,
so the head's two take a PodMonitor of their own. Both copy the `ray.io/cluster` pod label to `ray_io_cluster`, which
the dashboards filter on. With the `ray-token` Secret made first:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: ray-batch
  namespace: ray
spec:
  components:
    - name: hello
      type: kuberay/v1alpha1/ray-job
      properties:
        entrypoint: python -c "import ray; ray.init(); print(ray.cluster_resources())"
        cluster:
          authSecret: ray-token
      traits:
        - type: prometheus/v1alpha1/pod-monitor
          properties:
            port: metrics
            podTargetLabels: ["ray.io/cluster"]
            bearerToken:
              secret: ray-token
              key: auth_token
    - name: hello-head-metrics
      type: k8s-objects
      properties:
        objects:
          - apiVersion: monitoring.coreos.com/v1
            kind: PodMonitor
            metadata:
              name: hello-head
            spec:
              selector:
                matchLabels:
                  app.oam.dev/component: hello
                  ray.io/node-type: head
              podMetricsEndpoints:
                - port: as-metrics
                  authorization:
                    type: Bearer
                    credentials:
                      name: ray-token
                      key: auth_token
                  relabelings:
                    - sourceLabels: [__meta_kubernetes_pod_label_ray_io_cluster]
                      targetLabel: ray_io_cluster
                - port: dash-metrics
                  authorization:
                    type: Bearer
                    credentials:
                      name: ray-token
                      key: auth_token
                  relabelings:
                    - sourceLabels: [__meta_kubernetes_pod_label_ray_io_cluster]
                      targetLabel: ray_io_cluster
```

Prometheus reads the Secret from the monitor's namespace, so keep it beside the Ray clusters. `as-metrics` answers only
with `autoscaling` on. With `auth: disabled`, leave out `bearerToken` and the `authorization` lines.

The trait needs the [prometheus](/addons/catalog/prometheus/guide) addon, which the kuberay addon doesn't depend on: any
Prometheus Operator works with PodMonitors written by hand, as for the head's ports above, and the prometheus addon's
Prometheus picks up monitors in every namespace unless its `monitorLabels` is set.

### Grafana dashboards

KubeRay ships [Grafana dashboards](https://github.com/kuberay-project/kuberay/tree/v1.8.0/config/grafana) for Ray
clusters, Serve, Data, Train and the operator. The grafana-operator addon's `dashboard` component loads one by URL:

```yaml
    - name: ray-dashboard
      type: grafana-operator/v1alpha1/dashboard
      properties:
        source:
          url: https://raw.githubusercontent.com/ray-project/kuberay/v1.8.0/config/grafana/default_grafana_dashboard.json
```

grafana-operator fetches that URL from GitHub when it applies the dashboard, so it fails on a cluster with no way out
to the internet. There, put the JSON in a ConfigMap beside the Application, from a copy you keep with your own
manifests, and load it from that:

```shell
curl -sLO https://raw.githubusercontent.com/ray-project/kuberay/v1.8.0/config/grafana/default_grafana_dashboard.json
kubectl create configmap ray-dashboards -n ray --from-file=default_grafana_dashboard.json
```

```yaml
        source:
          configMap:
            name: ray-dashboards
            key: default_grafana_dashboard.json
```
