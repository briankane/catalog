---
title: NVIDIA GPU Operator
---

The nvidia-gpu-operator addon installs NVIDIA's
[GPU Operator](https://docs.nvidia.com/datacenter/cloud-native/gpu-operator/latest/overview.html), which turns a node
with an NVIDIA GPU into one pods can use: it runs the driver, the NVIDIA Container Toolkit, the device plugin that
advertises `nvidia.com/gpu`, GPU feature discovery's node labels, and DCGM exporter's metrics, on every GPU node it
finds, and nothing on the rest. Apps then ask for GPUs with a trait, and the platform team picks drivers per node pool
with a component.

It's the base the other GPU addons stand on. KServe's `accelerator`, kubeflow-trainer's and Volcano's GPU fields, and
Kueue's quotas all ask for `nvidia.com/gpu` and tolerate the `nvidia.com/gpu:NoSchedule` taint, which is what this addon
gives a node pool.

The addon's definitions are the `v1alpha1` API line of the `nvidia-gpu` crate, so an Application names each one in
full, as `nvidia-gpu/v1alpha1/gpu`; the installed definition is `nvidia-gpu-v1alpha1-gpu`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/nvidia-gpu-operator/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable nvidia-gpu-operator
```

This installs the GPU Operator chart `v26.7.3` from `https://helm.ngc.nvidia.com/nvidia` into `gpu-operator`, on every
cluster, or the ones `clusters` names. Check it is running:

```shell
vela status addon-nvidia-gpu-operator -n vela-system
kubectl get clusterpolicy cluster-policy -o jsonpath='{.status.state}'
```

The addon is healthy once the operator runs. It doesn't wait for the GPU nodes: a driver can take ten minutes to build
on a node, and a cluster with no GPUs yet is a fine place to install it. The ClusterPolicy says when the GPU stack is up:
`ready` once every GPU node runs it, `notReady` while one is still coming up.

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `chartInstall=false` installs the definitions
alone, beside a GPU Operator 26.3 or later installed some other way.

### Where the driver comes from

Pick `driver` for the nodes you have. Getting it wrong is the commonest way to a GPU node that never goes ready.

| Nodes | `driver` | Notes |
| --- | --- | --- |
| Bare metal, self-managed VMs, k3s and RKE2 | `operator` (the default) | The operator builds and loads the driver on each GPU node |
| Node pools that need different drivers | `pools` | One NVIDIADriver per pool, with the [`driver`](/addons/catalog/nvidia-gpu-operator/definitions/nvidia-gpu-v1alpha1-driver) component |
| EKS's NVIDIA AMIs, GKE and AKS GPU node pools, DGX OS | `preinstalled` | The node image carries the driver; the operator leaves it alone |

On EKS, GKE and AKS, also check whether the node image carries the NVIDIA Container Toolkit, and set `toolkit=false`
if it does. On K3s and RKE2, set `containerRuntime=k3s`, so the toolkit finds their containerd.

```shell
vela addon enable nvidia-gpu-operator driver=preinstalled toolkit=false
```

## Asking for GPUs

The [`gpu`](/addons/catalog/nvidia-gpu-operator/definitions/nvidia-gpu-v1alpha1-gpu) trait gives a container GPUs,
tolerates the GPU nodes' taint, and can pin the pods to GPU models and memory sizes by the labels GPU feature discovery
puts on each node:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: inference
  namespace: default
spec:
  components:
    - name: inference
      type: webservice
      properties:
        image: ghcr.io/example/inference:2.1.0
        ports:
          - port: 8000
            expose: true
      traits:
        - type: nvidia-gpu/v1alpha1/gpu
          properties:
            count: 1
            minMemory: 24576
```

A pod no GPU node can take waits as Pending, with `Insufficient nvidia.com/gpu` in its events: a trait's status can't
see the pods, so look at the workload in the resource tree, or `kubectl describe pod`.

### Sharing a GPU

`sharing` advertises each GPU as `sharedReplicas` GPUs (4 by default), so that many pods share it:

- `time-slicing`: the pods take turns on the GPU. There is no memory or fault isolation between them, so one pod can
  take all the memory, and a crash in one can take the others down.
- `mps`: CUDA's Multi-Process Service splits the GPU's memory and compute evenly between them.

Either way each share counts as one `nvidia.com/gpu` to the scheduler, to Kueue and to Volcano, so a quota of 8 GPUs is
8 shares. Pods keep asking for `nvidia.com/gpu`.

```shell
vela addon enable nvidia-gpu-operator sharing=time-slicing sharedReplicas=4
```

### MIG

On A100, H100 and later, a GPU can be split into MIG partitions. The layout is a node label the operator's MIG manager
acts on, an admin's choice per node:

```shell
kubectl label node <node> nvidia.com/mig.config=all-1g.10gb --overwrite
```

With `migStrategy=single` (the default), each partition is an `nvidia.com/gpu`. With `mixed`, each profile is a
resource of its own, such as `nvidia.com/mig-1g.10gb`, which the `gpu` trait's `resource` asks for.

## Drivers per node pool

With `driver=pools`, the operator installs drivers from NVIDIADriver resources rather than running one driver for every
node. The addon keeps one named `default` for every GPU node no other driver picks, at `driverVersion`. The
[`driver`](/addons/catalog/nvidia-gpu-operator/definitions/nvidia-gpu-v1alpha1-driver) component adds one for a node
pool, picked by node labels, with its own version and kernel modules. They're cluster-wide, so they belong in the
platform team's Application, not an app team's.

## Dynamic Resource Allocation

`allocation=dra` runs the GPU stack through Dynamic Resource Allocation: the operator deploys a GPUCluster in place of
the ClusterPolicy, and NVIDIA's DRA driver serves GPUs as devices of the `gpu.nvidia.com` class. Pods then claim them
with the [`gpu-claim`](/addons/catalog/nvidia-gpu-operator/definitions/nvidia-gpu-v1alpha1-gpu-claim) trait rather than
a resource limit, and `nvidia.com/gpu` is no longer advertised, so the `gpu` trait (and KServe's, trainer's and
Volcano's GPU fields) has nothing to ask for.

It needs chart v26.7.0 or later, Kubernetes 1.34.2 or later, and `installWith=flux` or `installWith=argo`, and the
addon refuses it otherwise, naming the cluster's version. The chart refuses to render a GPUCluster unless the cluster
serves DRA's DeviceClass, and KubeVela's own installer checks the chart in a dry run that doesn't see the cluster's
APIs, so it would refuse every cluster; Flux and Argo CD render against the cluster itself.

```shell
vela addon enable nvidia-gpu-operator allocation=dra installWith=argo
```

It is experimental in the GPU Operator, and so is `gpu-claim`. The two allocations can't run in one cluster, and
`sharing` is the device plugin's, so it isn't taken with `dra`. Switching an install on Flux or Argo CD to `dra` swaps
the ClusterPolicy for a GPUCluster. Moving from the default installer to Flux or Argo CD at the same time leaves the old
ClusterPolicy behind, and the operator refuses to run a GPUCluster beside it: delete it with
`kubectl delete clusterpolicy cluster-policy`.

## Monitoring

DCGM exporter always runs on each GPU node. `monitoring=true` adds ServiceMonitors for it and for the operator, which
the [prometheus addon](/addons/catalog/prometheus/guide) picks up. `dashboards=true` ships NVIDIA's DCGM exporter
dashboard as a ConfigMap the [grafana addon](/addons/catalog/grafana/guide) loads, in its NVIDIA folder: GPU
temperature, power, clocks, utilisation and framebuffer memory, per GPU.

```shell
vela addon enable nvidia-gpu-operator monitoring=true dashboards=true
```

## Beside HAMi, KAITO and Kueue

- **HAMi** brings its own device plugin, which shares GPUs by memory and cores, and needs NVIDIA's driver and toolkit,
  which this addon gives it. Two plugins can't register `nvidia.com/gpu` on one node, so take NVIDIA's off HAMi's
  nodes: `kubectl label node <node> nvidia.com/gpu.deploy.device-plugin=false`. The operator honours a label set to
  `false` by hand, and leaves it there. If HAMi has every GPU node, `devicePlugin=false` does it for all of them.
- **KAITO** ships its own GPU feature discovery, Node Feature Discovery and device plugin. Beside this addon, enable
  KAITO with `gpuFeatureDiscovery=false devicePlugin=false`. Where another Node Feature Discovery already runs, set
  `nodeFeatureDiscovery=false` here: two of them fight over the same labels and CRDs.
- **Kueue** quotas `nvidia.com/gpu` like any resource. A ResourceFlavor per GPU model selects on the
  `nvidia.com/gpu.product` label GPU feature discovery writes, so each model gets a quota of its own.
- **Karpenter** and other autoscalers: taint GPU node pools `nvidia.com/gpu:NoSchedule`. The operator's pods and the
  `gpu` trait tolerate it, so only GPU work lands there.

## A cluster without GPUs

The operator and Node Feature Discovery run on every cluster the addon targets. On a node with no NVIDIA GPU, Node
Feature Discovery finds none, and the operator schedules nothing there. So the ClusterPolicy sits at `ready` with
nothing to do, and enabling the addon on a whole fleet, GPU clusters or not, is safe.

## CRDs

The chart's CRDs (ClusterPolicy, NVIDIADriver, GPUCluster, the DRA driver's ComputeDomains, and Node Feature
Discovery's) are in its `crds/` folder, which Helm installs once and never upgrades. So the chart installs without
them, and a Job ahead of it applies them from the release's tag on GitHub, with server-side apply, on every install
and upgrade. Each cluster needs to reach `raw.githubusercontent.com`, or a mirror with the same layout named in
`crdsURL`. The chart's own CRD upgrade hook is turned off, as the Job does its work.

`version` takes an exact chart version, `v26.3.0` or later, with its `v`: a range is refused, since the CRDs come from
one release. The addon knows the CRDs of the 26.3 and 26.7 lines and refuses a line it hasn't seen, as a new line can
add CRDs. NVIDIA supports an upgrade within a line or to the next one, so 26.3 to 26.7 is allowed and a downgrade is
refused.

## Installing with Flux or Argo CD

`installWith=flux` installs the chart through a Flux HelmRelease (the fluxcd addon 4.0.0 or later), and
`installWith=argo` through an Argo CD Application (the argocd addon 1.0.0 or later). Both skip the chart's CRDs, which
the Job applies first, as on the default installer. If the GPU Operator is already installed, see
[An installed tool](/addons/catalog/nvidia-gpu-operator/already-running).

### Chart values

The parameters cover what most clusters set. Anything else in the chart goes in `values`, applied over what the
parameters set, as the chart's
[values.yaml for v26.7.3](https://github.com/NVIDIA/gpu-operator/blob/v26.7.3/deployments/gpu-operator/values.yaml)
names it. Nothing checks it, so it's at your own risk. See the [parameters](/addons/catalog/nvidia-gpu-operator/parameters)
for the rest.

## What only a GPU node shows

The addon is tested on clusters with no GPUs, with GPU nodes simulated by their labels and capacity. That proves what
is deployed where and what the definitions render. It doesn't prove the driver building and loading, the toolkit's
containerd configuration on K3s, `nvidia-smi` in a pod, time-slicing, MPS or MIG sharing a real GPU, DCGM's metrics, or
DRA allocating one. Those wait on a run on a real GPU node before the addon leaves the experimental registry.

## Disabling

```shell
vela addon disable nvidia-gpu-operator
```

Disabling removes the operator, Node Feature Discovery and every pod the operator ran, and leaves:

- the CRDs, on every installer, and any NVIDIADriver resources in them;
- the driver loaded on each GPU node until it reboots, with the toolkit's containerd configuration;
- the `nvidia.com/*` and `feature.node.kubernetes.io/*` labels on the nodes, where nothing pruned them;
- the `gpu-operator` namespace, empty.

On K3s, the operator takes over the `nvidia` RuntimeClass K3s ships, and disabling deletes it with the operator's own;
K3s applies it again from its `runtimes.yaml` manifest when the server restarts.

Clear them on each cluster, once nothing uses GPUs:

1. Delete the CRDs, and every resource in them:
   ```shell
   kubectl delete crd clusterpolicies.nvidia.com nvidiadrivers.nvidia.com gpuclusters.nvidia.com \
     computedomains.resource.nvidia.com computedomaincliques.resource.nvidia.com \
     nodefeatures.nfd.k8s-sigs.io nodefeaturegroups.nfd.k8s-sigs.io nodefeaturerules.nfd.k8s-sigs.io
   ```
2. Remove the node labels:
   ```shell
   for n in $(kubectl get nodes -o name); do
     kubectl label "$n" $(kubectl get "$n" -o json | jq -r '.metadata.labels | keys[] | select(startswith("nvidia.com/") or startswith("feature.node.kubernetes.io/")) | . + "-"')
   done
   ```
3. Reboot each GPU node to unload the driver.
