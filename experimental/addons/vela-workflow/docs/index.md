---
title: KubeVela Workflow
---

The vela-workflow addon runs [KubeVela Workflow](https://github.com/kubevela/workflow) on its own: a controller for
`WorkflowRun`, a workflow with no Application around it. A run is a list of steps, the same CUE steps an Application's
workflow uses, that apply, read and wait on Kubernetes objects and Applications, call out over HTTP, loop over a list
and suspend for someone to approve. It's the engine behind VelaUX's **Pipelines**: a pipeline is a WorkflowRun.

Reach for it where the work isn't one Application's delivery: releasing several Applications in order, a smoke test
and an approval between them, enabling addons across a fleet, or a job someone kicks off from VelaUX.

```yaml
apiVersion: core.oam.dev/v1alpha1
kind: WorkflowRun
metadata:
  name: release-shop
  namespace: shop
spec:
  workflowSpec:
    steps:
      - name: deploy
        type: apply-app
        properties:
          data:
            apiVersion: core.oam.dev/v1beta1
            kind: Application
            metadata:
              name: shop
              namespace: shop
            spec:
              components:
                - name: web
                  type: webservice
                  properties:
                    image: nginx:1.29
                    ports:
                      - port: 80
                        expose: true
      - name: smoke-test
        type: request
        properties:
          url: http://web.shop
      - name: approve
        type: suspend
      - name: announce
        type: print-message-in-status
        forEach:
          items: [payments, storefront]
        inputs:
          - from: each.item
            parameterKey: message
```

The run deploys the shop, waits until it's running, checks it answers, then stops at `approve`. Resume it with
`vela workflow resume release-shop -n shop -t workflow`, or from the pipeline's run page in VelaUX, and it announces
the release to each team.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable vela-workflow
```

This installs the controller, its admission webhook and the `WorkflowRun` CRD into `vela-system` on the hub, from the
vela-workflow chart. The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later.

`installWith=flux` installs the chart through a Flux HelmRelease (it needs the fluxcd addon 4.0.0 or later), and
`installWith=argo` through an Argo CD Application (the argocd addon 1.0.0 or later).

### On spokes too

The hub is where VelaUX's pipelines run, so it's the default. `clusters` names where the controller runs instead; keep
`local` in the list for the hub:

```shell
vela addon enable vela-workflow clusters=local,prod-eu
```

A run on a spoke uses the step definitions on that spoke: KubeVela's, and the chart's, which it applies wherever it runs.

## Step definitions

A run's steps are WorkflowStepDefinitions in `vela-system`. KubeVela 1.12 ships most of them (`apply-object`,
`read-object`, `request`, `suspend`, `step-group`, `notification` and the rest), and they work in a WorkflowRun as they
do in an Application. The addon adds its own four:

| Step | What it does |
| --- | --- |
| [`apply-app`](/addons/catalog/vela-workflow/definitions/apply-app) | Applies an Application, inline or from a ConfigMap, and waits until it's running |
| [`read-app`](/addons/catalog/vela-workflow/definitions/read-app) | Reads an Application into the step's outputs |
| [`addon-operation`](/addons/catalog/vela-workflow/definitions/addon-operation) | Enables, upgrades or disables a KubeVela addon with the vela CLI |
| [`chat-gpt`](/addons/catalog/vela-workflow/definitions/chat-gpt) | Deprecated: use `request` with a header from a Secret |

The chart also brings `apply-job`, which runs a Job and waits for it.

The chart only writes a step definition that's missing or that it wrote itself, so KubeVela's own steps on the hub stay
as KubeVela shipped them, through install, upgrade and disable. Chart 0.8.0 overwrote them and, on uninstall, deleted
them, which is why `version` can't go below 0.8.1.

`vela addon disable vela-workflow` leaves `apply-job` behind under `installWith=vela` and `installWith=argo`: neither
runs a Helm uninstall, and the chart only deletes its steps during one. Delete it by hand if nothing uses it:

```shell
kubectl -n vela-system delete workflowstepdefinition apply-job
```

## Running pipelines in VelaUX

Each project's **Pipelines** page lists its pipelines; a run opens on a graph of its steps, each with its phase, its
message, its inputs and outputs, and the log of any step that ran a pod. A suspended run is resumed from there, and a
`forEach` step shows its items as they finish.

## Parameters

The common ones are below; the [parameters reference](/addons/catalog/vela-workflow/parameters) has every one.

| Parameter | Default | What it does |
| --- | --- | --- |
| `version` | `0.8.1` | The vela-workflow chart, and so the controller, to install |
| `clusters` | the hub | Clusters to run the controller on |
| `replicas` | `1` | Controller replicas; one leads, the rest stand by |
| `highAvailability` | `false` | A PodDisruptionBudget keeping a controller up through node drains; needs `replicas` of 2 or more |
| `monitoring` | `false` | A ServiceMonitor for the controller's metrics; needs the prometheus addon |
| `suspendOnFailure` | `false` | Suspend a run when a step fails, so it can be fixed and resumed, rather than failing it |
| `celExpressions` | `false` | Let a run annotated `workflowrun.oam.dev/cel-expressions: "true"` use `$( )` expressions |
| `http.blockPrivateAddresses` | `false` | Refuse `request` and `webhook` calls to in-cluster and private addresses |
| `http.enabled` | `true` | Allow outbound HTTP from steps at all |
| `watchEventListeners` | `false` | Wake waiting runs from kube-trigger events; see below |

### Waking runs from events

A step that waits (on an Application becoming healthy, say) is checked again on a backoff, up to
`maxWorkflowWaitBackoffTime` seconds apart, a minute by default. With `watchEventListeners=true` the controller also
watches EventListeners, and a run wakes as soon as one named for it changes. [kube-trigger](/addons/catalog/kube-trigger)
writes them: its `record-event` action, on a Deployment becoming ready for instance, records an event on the
EventListener named in the object's `workflowrun.oam.dev/name` label.

```shell
vela addon enable vela-workflow watchEventListeners=true
```

The addon enables the kube-trigger addon with it, as the controller won't start without kube-trigger's EventListener
CRD: it waits two minutes for it, then exits and restarts, and reconciles no runs meanwhile.

## Security

A WorkflowRun's steps act as the controller, which the chart binds to `cluster-admin`. Anyone who can create a
WorkflowRun in any namespace can therefore do anything on the cluster. Grant `create` on `workflowruns` as you would
cluster-admin, and in VelaUX keep pipelines to projects whose members you'd trust with it.

`addon-operation` runs its Job as KubeVela's own ServiceAccount, `kubevela-vela-core`, by default, for the same reason.

## Disabling

```shell
vela addon disable vela-workflow
```

This uninstalls the controller and its webhook. The `WorkflowRun` CRD stays, and every run in it; KubeVela's own CRDs
and step definitions are untouched. With no controller nothing moves a run on, so one left waiting stays waiting until
the addon is enabled again.

## Upgrading and taking over

- [Upgrading from 0.7.3](/addons/catalog/vela-workflow/upgrading#upgrading-from-073), the addon released before this one.
- [Already running vela-workflow?](./already-running.md), for a controller installed with Helm, Flux or Argo CD.

A plain `helm install` of the chart writes the addon's four steps itself, so `vela addon enable` refuses them as
belonging to no addon. Add `--override-definitions`, and `releaseName=<the release>` to take the release over:

```shell
vela addon enable vela-workflow --override-definitions releaseName=workflow
```
