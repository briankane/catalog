---
title: LeaderWorkerSet
---

The leaderworkerset addon installs [LeaderWorkerSet](https://lws.sigs.k8s.io/), a Kubernetes SIG Apps controller that
runs pods in groups: a leader and its workers, started, scaled, updated and replaced as one unit. It is how a model too
big for one node is served across several (vLLM with Ray, SGLang, TensorRT-LLM), and how llm-d runs its multi-node and
prefill/decode pools. Its DisaggregatedSet API, which groups LeaderWorkerSets by role, comes with it.

The addon installs the controller and its CRDs only. The groups are Applications you write with the addon's
`leaderworkerset/v1alpha1/leader-worker-set` component, the `v1alpha1` API line of the `leaderworkerset` crate: an
Application names it in full, and the installed definition is `leaderworkerset-v1alpha1-leader-worker-set`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named, and the
[component's page](/addons/catalog/leaderworkerset/definitions/leaderworkerset-v1alpha1-leader-worker-set) for its
fields.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable leaderworkerset
```

This installs LeaderWorkerSet `1.1.0` from its OCI chart, `oci://registry.k8s.io/lws/charts/lws`, in the `lws-system`
namespace, on the hub. Check it's running:

```shell
vela status addon-leaderworkerset -n vela-system
```

The addon needs KubeVela 1.12 or later and Kubernetes 1.34 or later, which LeaderWorkerSet 1.0 and later require.
`version` takes an exact release of LeaderWorkerSet 1.0 or 1.1, written with or without its `v`: the chart is pulled by
its tag, and the CRDs come from the same release, so every installer takes an exact version. A later minor comes with a
later version of the addon.

### Clusters

The controller goes on the hub alone by default. Name other clusters to put it there instead, or as well:

```shell
vela addon enable leaderworkerset --clusters=gpu-1,gpu-2
```

The crate's definitions are installed on the hub either way, for the Applications that place groups on each cluster.

### CRDs

LeaderWorkerSet's chart keeps its three CRDs in `crds/`, 2.9 MiB of them, which Helm never upgrades and which would
pass the 1 MiB Secret a Helm release is kept in. So a short Job applies them first, from the release's own tag
(`charts/lws/crds/` in `kubernetes-sigs/lws`), on every cluster, on every install and upgrade, and the chart installs
without them. `crdsURL` points the Job at a mirror. The CRDs stay when the addon is disabled.

### The checks

Before it changes anything, each install, upgrade and parameter change runs a guard on every cluster: it refuses where
a LeaderWorkerSet controller the addon can't take over already runs, such as one applied from LeaderWorkerSet's
manifests, as two controllers would fight over every group. A plain `helm install` of the `lws` release in
`lws-system`, the way LeaderWorkerSet's own docs install it, is taken over in place. See
[Already running leaderworkerset?](#already-running-leaderworkerset).

After the deploy, a check waits until the controller is ready, the CRDs are established and both webhook
configurations carry a CA, so the first group an Application writes is admitted rather than refused by a webhook still
starting. A refusal shows in `vela status` only as a step not healthy; the reason is in the Job's log:

```shell
kubectl -n vela-system get jobs | grep -E '^(guard|verify)-'
kubectl -n vela-system logs job/<the job>
```

### Metadata protection

From 1.1, LeaderWorkerSet protects the labels and annotations it manages with a ValidatingAdmissionPolicy, so only its
controller and Kubernetes' own controllers write them. It trusts the controller manager's per-controller service
accounts, which kubeadm, k3s and the managed clouds use (`--use-service-account-credentials=true`). Where the
controller manager runs as one shared identity, LeaderWorkerSet's pods are refused at creation: turn the policy off
there with `metadataProtection=false`.

### Parameters

The [parameters](/addons/catalog/leaderworkerset/parameters) cover the controller's replicas and a
PodDisruptionBudget (`highAvailability`), monitoring, cert-manager certificates, the alpha feature gates (with
`AutoComputeDomain`'s RBAC when it's on), a gang scheduler, and the controller pod's resources and placement.
`values` (Overrides) takes the chart's own values, applied over what the parameters set, as the
[chart's values](https://github.com/kubernetes-sigs/lws/blob/v1.1.0/charts/lws/values.yaml) name them. Nothing checks
them.

## A group of pods

An Application in the team's own namespace runs the groups. Each pod of a group knows its leader through
`LWS_LEADER_ADDRESS`, so a multi-node engine needs no discovery of its own:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: echo-groups
  namespace: ml-team
spec:
  components:
    - name: echo
      type: leaderworkerset/v1alpha1/leader-worker-set
      properties:
        replicas: 2
        size: 3
        image: busybox:1.37
        command: ["sh", "-c", "echo worker $LWS_WORKER_INDEX of $LWS_GROUP_SIZE, leader $LWS_LEADER_ADDRESS; sleep infinity"]
```

That makes two groups of three pods, `echo-0` and `echo-1` the leaders, `echo-0-1` and `echo-0-2` the first group's
workers. Delete any pod of a group and LeaderWorkerSet replaces the whole group, since a half-group can't serve; set
`restartPolicy: None` to restart the pod alone.

## Upgrading

LeaderWorkerSet's patch releases come through `version`. A minor is one step at a time, never back: its release notes
carry urgent upgrade notes for each minor (1.1 turned on metadata protection, and always installs the DisaggregatedSet
webhook), so read them first. Going from 1.0 to 1.1 re-validates DisaggregatedSets on their next change.

## Disabling

```shell
vela addon disable leaderworkerset
```

`vela addon disable` refuses while an Application uses the `leader-worker-set` component, and while an addon that
depends on this one, such as llm-d, is enabled. LeaderWorkerSets written by hand aren't seen: with the controller gone,
their groups are no longer recreated, rolled out or scaled, and pods it holds with its
`leaderworkerset.sigs.k8s.io/group-restart-budget-cleanup` finalizer stay `Terminating`. Delete them before you
disable:

```shell
kubectl get leaderworkersets,disaggregatedsets -A
```

The CRDs stay, as the Job applied them outside the Helm release, and so does the `lws-system` namespace, empty, since
Helm never deletes a namespace it created. Once you won't enable the addon again:

```shell
kubectl delete crd leaderworkersets.leaderworkerset.x-k8s.io disaggregatedsets.disaggregatedset.x-k8s.io disaggregatedsetrolescalers.disaggregatedset.x-k8s.io
kubectl delete namespace lws-system
```

## Already running leaderworkerset?

See [Already running leaderworkerset?](/addons/catalog/leaderworkerset/already-running) for how the addon takes on an
install it didn't make: a plain Helm release, an Argo CD Application, a Flux HelmRelease or something else.
