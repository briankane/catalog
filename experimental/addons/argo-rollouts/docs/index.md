---
title: Argo Rollouts
---

The argo-rollouts addon installs [Argo Rollouts](https://argoproj.github.io/rollouts/), which takes an app from one
version to the next a step at a time: a canary that moves a share of the pods, or of the traffic, across and pauses
along the way, or a blue-green that brings the new version up whole beside the old one before switching over. Each
step can check metrics first, so a bad release stops, and goes back, before it reaches everyone.

You keep writing a `webservice`. The [`rollout`](/addons/catalog/argo-rollouts/definitions/argo-rollouts-v1alpha1-rollout)
trait puts its Deployment under a Rollout, and every trait you already use on it (`env`, `sidecar`, `storage`,
`gateway` and the rest) keeps working, since the Rollout takes its pod template from the Deployment.

The addon's definitions are the `v1alpha1` API line of the `argo-rollouts` crate, so an Application names each one in
full, as `argo-rollouts/v1alpha1/rollout`; the installed definition is `argo-rollouts-v1alpha1-rollout`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/argo-rollouts/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable argo-rollouts
```

This installs the argo-rollouts chart `2.43.12` (Argo Rollouts 1.10.2) from `https://argoproj.github.io/argo-helm`
into `argo-rollouts`, on every cluster, or the ones `clusters` names: the controller has to run wherever the apps it
rolls out do. Check it is running:

```shell
vela status addon-argo-rollouts -n vela-system
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.32 or later, the oldest Argo Rollouts 1.10 is tested on.
`chartInstall=false` installs the definitions alone, for a cluster already running Argo Rollouts some other way (an
Argo CD shop often does).

`version` takes a chart version from `2.43.0`, exact or a range within major 2 such as `^2.43.0`, which upgrades Argo
Rollouts whenever a newer chart in it is published. Going back to an older chart is refused, as are a new major until
someone has looked at it.

### CRDs

The chart installs its five CRDs (Rollout, AnalysisTemplate, ClusterAnalysisTemplate, AnalysisRun, Experiment) from
its templates, so an upgrade updates them. Disabling the addon always leaves them: every Rollout lives in one, its pods
go with it, and the Deployments it took over sit at no replicas.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later; `installWith=argo`
writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the experimental registry, and
the addon enables either dependency when it is missing; an older one already enabled is refused.

```shell
vela addon enable argo-rollouts installWith=argo
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/argo-rollouts/parameters) page. For a
chart setting with no parameter, the hidden `values` parameter passes
[chart values](https://github.com/argoproj/argo-helm/blob/argo-rollouts-2.43.12/charts/argo-rollouts/values.yaml) as
they are. They override what the parameters set. Nothing checks them, so use it at your own risk.

The controller runs one replica. One leads and any others stand by, so `replicas` of 2 or more only shortens a
failover; `highAvailability` adds a PodDisruptionBudget, and needs them.

`gatewayAPI=true` loads the [Gateway API plugin](https://github.com/argoproj-labs/rollouts-plugin-trafficrouter-gatewayapi),
so a canary moves traffic by weight on an HTTPRoute rather than by counting pods. It copies the plugin in from its
image at start, so it needs no download from GitHub, and `imageRegistry` mirrors it with the rest. The clusters need
the Gateway API CRDs and something serving them, such as the envoy-gateway addon. `trafficRouterPlugins` and
`metricProviderPlugins` load any other plugin, by URL.

`dashboard=true` runs the Argo Rollouts dashboard, read-only by default. It has no sign-in: anyone who reaches it sees
every Rollout, and with `dashboardReadOnly=false` can promote and abort them. Keep it behind a port-forward, or run
`kubectl argo rollouts dashboard` on your own machine, which acts with your own access.

`monitoring=true` gives the controller a ServiceMonitor, for the prometheus addon to scrape.

Already running Argo Rollouts, from a `helm install`, your own Argo CD Application or a Flux HelmRelease?
[Already running argo-rollouts?](/addons/catalog/argo-rollouts/already-running) has what the addon does with it, what it
refuses, and how to hand it over.

## Rolling out an app

A `webservice` with the `rollout` trait, and a workflow that stops for a person to say yes half way. This is Argo's
demo app, which paints its version's colour:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: default
spec:
  components:
    - name: storefront
      type: webservice
      properties:
        image: argoproj/rollouts-demo:blue
        ports:
          - port: 8080
            expose: true
      traits:
        - type: argo-rollouts/v1alpha1/rollout
          properties:
            replicas: 5
            canary:
              steps:
                - setWeight: 20
                - pause: {}
                - setWeight: 60
                - pause:
                    duration: 2m
  workflow:
    steps:
      - name: deploy
        type: deploy
      - name: canary-paused
        type: argo-rollouts/v1alpha1/wait
        properties:
          component: storefront
          until: Paused
      - name: approve
        type: suspend
      - name: promote
        type: argo-rollouts/v1alpha1/promote
        properties:
          component: storefront
      - name: finished
        type: argo-rollouts/v1alpha1/wait
        properties:
          component: storefront
```

The first version comes straight up, as there's nothing to step from. Change the image to `argoproj/rollouts-demo:yellow`
and apply it again: a fifth of the pods move to yellow, and the Rollout pauses. The `deploy` step finishes there,
since a pause counts as healthy (otherwise it would wait for good on a pause only a promote can end), and the workflow
stops at `approve`:

```shell
vela status shop
vela workflow resume shop
```

`promote` takes it on to 60%, then the two-minute pause runs out by itself, and `finished` waits until every pod is
yellow. Had something gone wrong, a `kubectl argo rollouts abort storefront` or the
[`abort`](/addons/catalog/argo-rollouts/definitions/argo-rollouts-v1alpha1-abort) step puts everything back on blue.

The trait's status says where the Rollout is: `Paused at step 2 of 4 (CanaryPauseStep): 1/5 on the new version.
Promote it to go on`.

The crate's definitions:

| Definition | Type | What it is |
| --- | --- | --- |
| [`rollout`](/addons/catalog/argo-rollouts/definitions/argo-rollouts-v1alpha1-rollout) | Trait | Rolls the component's Deployment out as a canary or blue-green |
| [`analysis-template`](/addons/catalog/argo-rollouts/definitions/argo-rollouts-v1alpha1-analysis-template) | Component | Metrics from Prometheus, Datadog or a web endpoint, and what passes |
| [`promote`](/addons/catalog/argo-rollouts/definitions/argo-rollouts-v1alpha1-promote) | Workflow step | Takes a Rollout past the pause it waits at, or to the end |
| [`abort`](/addons/catalog/argo-rollouts/definitions/argo-rollouts-v1alpha1-abort) | Workflow step | Sends a Rollout back to its stable version |
| [`wait`](/addons/catalog/argo-rollouts/definitions/argo-rollouts-v1alpha1-wait) | Workflow step | Waits for a Rollout to be healthy, or paused |
| [`analysis`](/addons/catalog/argo-rollouts/definitions/argo-rollouts-v1alpha1-analysis) | Workflow step | Runs an analysis once, as a gate between environments |

### Traits that set replicas

The Rollout runs the pods and keeps the Deployment at none. A trait that writes the Deployment's replicas would fight
it on every reconcile, so the `rollout` trait refuses to sit beside `scaler`, `hpa`, `cpuscaler`, or the keda addon's
autoscalers. Use the trait's own `autoscaling` instead, which scales the Rollout.

It refuses Kruise Rollout's traits on the same component too (the kruise-rollout addon's
`kruise-rollout/v1alpha1/rollout`, `kruise-rollout` and `rolling-release`): two controllers would each take the
Deployment's rollout.

### Taking the trait off

Taking the trait off deletes the Rollout and its pods, and the Deployment is still at none: an outage. Bring the
Deployment back first:

1. Set `scaleDown: never` on the trait, and apply. The Rollout stops scaling the Deployment down from here on.
2. Scale the Deployment back up, and wait until its pods are ready:

   ```shell
   kubectl -n default scale deployment storefront --replicas=5
   kubectl -n default rollout status deployment storefront
   ```

3. Take the trait off, and apply.

## Analysis

An [`analysis-template`](/addons/catalog/argo-rollouts/definitions/argo-rollouts-v1alpha1-analysis-template) says what
to measure, and what passes. A canary step runs it and goes on only if it does; background analysis runs it the
whole way through and aborts on the first failure. It reads the prometheus addon's Prometheus unless told otherwise.
The [`analysis`](/addons/catalog/argo-rollouts/definitions/argo-rollouts-v1alpha1-analysis) step runs one outside any
Rollout, as a gate before the next environment.

No definition takes a credential's value: a Datadog key or a web check's token is read from a Secret in the
Application's namespace, which the definition names.

## Promote and abort

`promote` and `abort` run `kubectl argo rollouts` in a Job beside the Rollout, under a ServiceAccount allowed to read
and patch that one Rollout and nothing else, then wait for the Rollout to act on it. They leave the Job, its
ServiceAccount, Role and RoleBinding in the namespace, recorded with the Application, and its logs say what happened.
Patching the Rollout from the step itself won't do: a promote clears status the Application never wrote, which
KubeVela's apply leaves alone.

## The resource tree

The addon tells VelaUX's resource tree what Argo Rollouts makes for a Rollout: its ReplicaSets, analysis runs and
experiments, and their pods, under the Rollout.

## Disabling

```shell
vela addon disable argo-rollouts
```

Disabling is refused while an Application still uses one of the addon's definitions: take the `rollout` trait off
first (see [Taking the trait off](#taking-the-trait-off)). `--force` disables it anyway; the controller goes, nothing
moves a Rollout on, and its pods keep running as they were.

Disabling uninstalls the controller and the dashboard. It leaves, on every installer:

- The CRDs, and every Rollout, AnalysisTemplate and AnalysisRun in them. To remove them, once nothing uses them:

  ```shell
  kubectl get crd -o name | grep argoproj.io | grep -E 'rollouts|analysis|experiments' | xargs kubectl delete
  ```

- The namespace. Once nothing else of yours is in it, on each cluster the addon ran on:

  ```shell
  kubectl delete namespace argo-rollouts
  ```
