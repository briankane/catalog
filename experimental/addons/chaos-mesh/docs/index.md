---
title: Chaos Mesh
---

The chaos-mesh addon installs [Chaos Mesh](https://chaos-mesh.org), the CNCF project for chaos engineering on
Kubernetes. Chaos Mesh breaks things on purpose, inside running pods: it kills them, slows or cuts their network,
loads their CPU and memory, and fails or delays the HTTP requests they serve, so you can prove an application survives
before production proves it for you.

The addon brings two definitions that point Chaos Mesh at an Application's own pods:

- a workflow step, `experiment`, that runs one fault as part of a rollout, with an HTTP health check beside it, and
  passes once the application has come through it;
- a trait, `schedule`, that runs a fault against a component on a cron schedule, for a standing game day.

Both are the `v1alpha1` API line of the `chaos-mesh` crate, so an Application names them in full, as
`chaos-mesh/v1alpha1/experiment` and `chaos-mesh/v1alpha1/schedule`; the installed definitions are
`chaos-mesh-v1alpha1-experiment` and `chaos-mesh-v1alpha1-schedule`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named, and the
reference pages for the [experiment step](/addons/catalog/chaos-mesh/definitions/chaos-mesh-v1alpha1-experiment) and
the [schedule trait](/addons/catalog/chaos-mesh/definitions/chaos-mesh-v1alpha1-schedule) for their fields.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable chaos-mesh
```

This installs the Chaos Mesh chart `2.8.10` from `https://charts.chaos-mesh.org` into `chaos-mesh` on the hub: the
controller manager, a daemon on every node, the Chaos Dashboard and a DNS server for DNS faults. A Job applies Chaos
Mesh's CRDs first, from the release's own manifest, on every install and upgrade.

```shell
vela status addon-chaos-mesh -n vela-system
kubectl -n chaos-mesh get pods
```

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `chartInstall=false` installs the definitions
alone, for a cluster that already runs Chaos Mesh some other way.

`version` takes an exact chart version, 2.8.0 or later: the CRDs Job applies one release's CRDs, so a range is refused.
2.8 is the first line whose supported Kubernetes reaches 1.33. Upgrades move a minor at a time, and a version can't go
back, since older CRDs would be applied under live experiments.

### Your container runtime

The daemon injects faults through the container runtime's socket on each node, which sits in a different place on
each distribution. `runtime` picks it: `containerd` (the default, for most managed clusters), `k3s` (k3s and RKE2,
k3d included), `microk8s` or `crio`. `socketPath` sets the socket for any other layout. Docker isn't offered:
dockershim is gone from every Kubernetes the addon supports.

```shell
vela addon enable chaos-mesh runtime=k3s
```

A wrong runtime shows up as a fault that never reaches a pod, with the daemon's error in the step's message, such as
`unable to flush ip sets` for a network fault. Chaos Mesh can't recover what it never injected, so that fault then
waits on its finalizer, `Terminating`, until the runtime is set right, and goes by itself after.

### Which namespaces can be broken

Chaos Mesh injects only into namespaces annotated `chaos-mesh.org/inject=enabled`, so nothing anywhere is touched
until a namespace opts in:

```shell
kubectl annotate namespace shop chaos-mesh.org/inject=enabled
```

`filterNamespaces=false` lifts that, letting any namespace be targeted. The definitions keep to their Application's
own namespace and pods either way: a step or trait never reaches another Application, whatever its labels say.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart through a Flux HelmRelease (needs the fluxcd addon 4.0.0 or later), and
`installWith=argo` through an Argo CD Application (needs the argocd addon 1.0.0 or later). Either addon is enabled
first if it isn't already. The chart makes new certificates for its webhooks and daemon every time it renders, with a
random annotation that restarts the controller manager and the daemons to load them. On Argo CD the addon leaves those
Secrets, the webhooks' `caBundle` and that annotation out of the Application's diff, so a fresh render changes nothing
on the cluster. On vela and Flux, each upgrade of the addon makes new certificates and restarts both, which is
harmless between experiments. With `certManager=true` cert-manager issues the certificates instead, and they stay put
on every installer.

### Parameters

The [parameters page](/addons/catalog/chaos-mesh/parameters) lists every parameter. `values` takes any of the chart's
own [values](https://github.com/chaos-mesh/chaos-mesh/blob/v2.8.10/helm/chaos-mesh/values.yaml), applied over what the
parameters set, such as `dnsServer.create: false` to leave out the DNS server where no one runs DNS faults.

## Running an experiment in a rollout

The `experiment` step runs one fault against the Application's pods for `duration`, then removes it. Put it after the
deploy, and the workflow only goes on once the application has come through the fault:

```yaml
workflow:
  steps:
    - name: deploy
      type: apply-component
      properties:
        component: web
    - name: kill-half
      type: chaos-mesh/v1alpha1/experiment
      properties:
        component: web
        fault:
          pod: {}
        mode: fixed-percent
        value: 50
        duration: 2m
        statusCheck:
          url: http://web.shop.svc.cluster.local
```

While the fault runs, the step says how many pods it reached; after a kill, how many are ready again. `statusCheck` has Chaos Mesh's controller call the URL
every few seconds, and the step stops the fault and fails the moment the check fails `failureThreshold` times in a row.
The fault and the check are deleted when the step ends, pass or fail.

The typed faults are `pod` (kill pods or containers, or make pods fail), `network` (delay, loss, duplication,
corruption, bandwidth, or a partition from other pods or hosts outside the cluster), `stress` (CPU and memory) and
`http` (abort, delay or rewrite requests and responses). `custom` takes any other Chaos Mesh fault, IOChaos, TimeChaos,
DNSChaos, JVMChaos, KernelChaos or BlockChaos, written as its spec; the step still sets which pods and for how long.

## Game days on a schedule

The `schedule` trait runs a fault against its component on a cron schedule, in the addon's `timezone` (UTC unless set):

```yaml
traits:
  - type: chaos-mesh/v1alpha1/schedule
    properties:
      schedule: "0 10 * * 1-5"
      fault:
        pod: {}
```

Each run is a fault of its own, which Chaos Mesh recovers after `duration`. `paused: true` stops new runs and keeps the
schedule. The trait's status says when it last ran; the Chaos Dashboard shows how each run went.

## The Chaos Dashboard

The dashboard runs by default, behind a ClusterIP Service: reach it with a port-forward.

```shell
kubectl -n chaos-mesh port-forward svc/chaos-dashboard 2333:2333
```

It signs you in with a ServiceAccount token, and shows and changes only what that account may. A manager for the
`shop` namespace alone:

```yaml
apiVersion: v1
kind: ServiceAccount
metadata:
  name: chaos-manager
  namespace: shop
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: chaos-manager
  namespace: shop
rules:
  - apiGroups: [""]
    resources: ["pods", "namespaces"]
    verbs: ["get", "list", "watch"]
  - apiGroups: ["chaos-mesh.org"]
    resources: ["*"]
    verbs: ["get", "list", "watch", "create", "delete", "patch", "update"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: chaos-manager
  namespace: shop
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: Role
  name: chaos-manager
subjects:
  - kind: ServiceAccount
    name: chaos-manager
    namespace: shop
```

Then paste the token this prints into the dashboard's sign-in:

```shell
kubectl -n shop create token chaos-manager
```

A viewer takes `get`, `list` and `watch` alone. The addon makes no account and no token itself, so nothing credential-like is written into an Application.
`dashboard.persistence` keeps the dashboard's history of experiments on a volume claim, which otherwise goes with the
pod. `dashboard.enabled=false` leaves the dashboard out; the definitions don't need it.

## Monitoring

`monitoring=true` adds PodMonitors for the controller manager, the daemons and the dashboard, which need the Prometheus
operator's CRDs from the prometheus addon. The chart's own bundled Prometheus stays off.

## Fleets

The addon installs Chaos Mesh on the hub. `clusters` names others, each of which gets a Chaos Mesh of its own:

```shell
vela addon enable chaos-mesh clusters='{staging,perf}'
```

A step against pods an Application deploys to another cluster gives that cluster as `cluster`.

## Already running

A Chaos Mesh installed with `helm install chaos-mesh` into `chaos-mesh` is taken over in place. See
[Already running chaos-mesh?](./already-running.md) for that, and for releases Argo CD or Flux already holds.

## Disabling

Disabling uninstalls Chaos Mesh, the dashboard's volume claim with it. KubeVela refuses to disable it while an
Application still uses the experiment step or the schedule trait. It leaves, on every installer and every cluster:

- Chaos Mesh's CRDs, which the CRDs Job applied and nothing uninstalls;
- the `chaos-mesh` namespace, empty, unless `certManager` was on: then it keeps the four certificate Secrets
  cert-manager wrote (`chaos-mesh-ca`, `chaos-mesh-webhook-certs`, `chaos-mesh-daemon-certs`,
  `chaos-mesh-daemon-client-certs`). Delete them before enabling again with `certManager` off, or the chart can't
  take them over;
- any fault or Schedule still in a namespace: delete those first, as nothing recovers a running fault once the
  controller has gone. `kubectl get podchaos,networkchaos,stresschaos,httpchaos,schedules -A` lists them.
