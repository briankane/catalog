# NVIDIA GPU Operator (experimental)

Installs NVIDIA's [GPU Operator](https://docs.nvidia.com/datacenter/cloud-native/gpu-operator/latest/overview.html),
which runs the driver, the NVIDIA Container Toolkit, the device plugin, GPU feature discovery and DCGM exporter on
every GPU node it finds, into `gpu-operator`, on every cluster, or the ones `clusters` names.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable nvidia-gpu-operator                         # GPU Operator v26.7.3, driver run by the operator
vela addon enable nvidia-gpu-operator driver=preinstalled     # EKS NVIDIA AMIs, GKE and AKS GPU pools, DGX OS
vela addon enable nvidia-gpu-operator installWith=flux        # through a Flux HelmRelease; needs the fluxcd addon 4.0.0 or later
```

| Definition | Type | What it is |
| --- | --- | --- |
| `nvidia-gpu/v1alpha1/gpu` | Trait | GPUs for a container through the device plugin, with the GPU nodes' toleration and model or memory affinity |
| `nvidia-gpu/v1alpha1/gpu-claim` | Trait | Experimental: GPUs claimed through Dynamic Resource Allocation, with `allocation=dra` |
| `nvidia-gpu/v1alpha1/driver` | Component | An NVIDIADriver: the driver one node pool runs, with `driver=pools` |

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later (1.34.2 for `allocation=dra`, which installs with Flux or Argo CD). `version` is an exact chart
version from v26.3.0, on the 26.3 or 26.7 line. The CRDs come from the release's tag through a Job and upgrade with it;
disabling leaves them.

Tested on clusters with GPU nodes simulated by labels and capacity only: the driver, toolkit, sharing and metrics on a
real GPU are still to be proven.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/nvidia-gpu-operator/guide.
