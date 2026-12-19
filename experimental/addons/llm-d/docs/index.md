---
title: llm-d
---

The llm-d addon serves large language models with [llm-d](https://llm-d.ai/). A pool of model servers, vLLM on GPUs
or CPUs, sits behind llm-d's router, whose endpoint picker sends each request to the server best placed to answer it:
the one with the prompt's prefix already in its KV cache, or the least loaded. That's the difference from a plain
Service, which spreads requests evenly whatever each server holds.

The addon installs the CRDs pools need. The pools themselves are Applications you write with its two definitions,
which are the `v1alpha1` API line of the `llm-d` crate, so an Application names each one in full, as
`llm-d/v1alpha1/model-server`; the installed definition is `llm-d-v1alpha1-model-server`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named.

| Definition | Type | What it makes |
| --- | --- | --- |
| `llm-d/v1alpha1/inference-pool` | Component | An InferencePool and its endpoint picker, behind its own Envoy proxy or a Gateway's |
| `llm-d/v1alpha1/model-server` | Component | A pool's model servers: one node each, across nodes, or split into prefill and decode |

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable llm-d
```

This enables the [leaderworkerset addon](/addons/catalog/leaderworkerset/) first, which runs model servers across
nodes and split into prefill and decode, then applies three CRDs on the hub:

| CRD | From |
| --- | --- |
| `inferencepools.inference.networking.k8s.io` | Gateway API Inference Extension `v1.6.2` |
| `inferenceobjectives.llm-d.ai` | llm-d router, at the addon's `version` |
| `inferencemodelrewrites.llm-d.ai` | llm-d router, at the addon's `version` |

Nothing else runs in the cluster for llm-d: there's no controller. Each pool's endpoint picker and model servers run
in that pool's own namespace, from its own Application. Check the addon is enabled:

```shell
vela status addon-llm-d -n vela-system
```

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `version` is the llm-d release, `1.1.0` by
default or `1.0.0`. Each release pins its router chart, endpoint picker, simulator and vLLM:

| llm-d | vLLM | Inference Extension | Router chart and images |
| --- | --- | --- | --- |
| `1.1.0` | `v0.34.0` | `v1.6.2` | `v1.1.0` |
| `1.0.0` | `v0.31.0` | `v1.6.2` | `v1.0.0` |

The addon's `version` pins the CRDs. Each pool picks its router and images with its own `release` field, `1.1.0` by
default: keep the two the same.

### CRDs another tool installed

KServe's addon with `llm=true` installs the same three CRDs from its own chart. Two owners would apply different
releases over each other, so the addon refuses to install CRDs another tool owns, naming it:

```
existing-install refused: inferencepools.inference.networking.k8s.io belongs to Helm release kserve-llmisvc-resources (kserve); ...
Nothing was changed. Enable llm-d with crds=existing to use the CRDs already here, or remove them first
```

Use those instead:

```shell
vela addon enable llm-d crds=existing
```

With `crds=existing` the addon applies no CRDs and only checks that the three are there and serve what llm-d's router
writes.

### The checks

Two checks run as Jobs in `vela-system` on every enable, upgrade and parameter change, then go:

| Check | When | Refuses |
| --- | --- | --- |
| `existing-install` | Before anything is applied | CRDs another tool owns, with `crds=install`; a missing CRD, with `crds=existing` |
| `crds-ready` | After the CRDs are applied | Until each is established, serves the version the router writes and, with `crds=install`, carries its release's bundle annotation |

`crds-ready` naming another release means the manifests at `crdsURL` aren't that release's.

### Gateways

By default every pool is standalone: an Envoy proxy beside its endpoint picker takes its requests. To route pools
through a Gateway instead, enable the addon with a gateway:

```shell
vela addon enable envoy-gateway aiGateway=true inferencePools=true
vela addon enable llm-d gateway=envoy-gateway
```

`gateway=envoy-gateway` enables the gateway-api and envoy-gateway addons too, but can't pass them parameters: enable
envoy-gateway yourself first, as above, so its Gateways take InferencePool backends. `gateway=existing` is for a Gateway
that speaks the Inference Extension the cluster already runs, such as Istio's. See [Gateway mode](/addons/catalog/llm-d/gateway-mode).

### Parameters

| Parameter | Default | What it does |
| --- | --- | --- |
| `version` | `1.1.0` | llm-d release whose CRDs to install: `1.1.0` or `1.0.0` |
| `crds` | `install` | `install` applies the CRDs; `existing` uses those already on the cluster |
| `gateway` | `none` | `none`, `envoy-gateway` (enables gateway-api and envoy-gateway) or `existing` |
| `crdsURL.inferenceExtension` | GitHub releases | Mirror of the Inference Extension's release files |
| `crdsURL.router` | GitHub releases | Mirror of llm-d router's release files |
| `clusters` | the hub | Clusters to install the CRDs on, where pools run |

## A pool

A pool is two components: an `inference-pool`, named for the pool, and the `model-server` components that serve it,
naming the pool in `pool`. This one runs llm-d's inference simulator, which answers in vLLM's API without a model or
a GPU, so it's a quick way to see the router at work:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: chat
  namespace: ml
spec:
  components:
    - name: qwen
      type: llm-d/v1alpha1/inference-pool
    - name: qwen-sim
      type: llm-d/v1alpha1/model-server
      properties:
        pool: qwen
        engine: simulator
        servedName: Qwen/Qwen2.5-0.5B-Instruct
        replicas: 2
```

The pool is healthy once its endpoint picker is available, and its message gives its address,
`http://qwen-epp.ml.svc/v1`. Send it a request from your machine:

```shell
kubectl -n ml port-forward svc/qwen-epp 8000:80
curl -s localhost:8000/v1/chat/completions -H 'Content-Type: application/json' \
  -d '{"model": "Qwen/Qwen2.5-0.5B-Instruct", "messages": [{"role": "user", "content": "Hello"}]}'
```

The `model` in a request is a model server's `servedName`: by default the Hugging Face id it serves, or the component's
name. For a real model, swap the simulator for vLLM and say where the model comes from; see [Models](/addons/catalog/llm-d/models):

```yaml
    - name: qwen-vllm
      type: llm-d/v1alpha1/model-server
      properties:
        pool: qwen
        engine: vllm
        gpus: 1
        model:
          huggingFace:
            id: Qwen/Qwen2.5-0.5B-Instruct
```

`engine: vllm-cpu` runs vLLM's CPU build instead, for a small model on nodes without a GPU.

### Scheduling

The pool's `scheduling` is how its endpoint picker chooses:

| `scheduling` | Chooses |
| --- | --- |
| `load-aware` | By queue length, KV cache use and prefix cache: llm-d's default |
| `prefix-cache` | The server likely to hold the prompt's prefix in its cache, then the least token load: llm-d's optimised baseline |
| `random` | Any server: a baseline to compare against |
| `prefill-decode` | A prefill server for the prompt, then a decode server for the answer, for split model servers |

`objectives` give the pool's traffic priorities, which the endpoint picker sheds lowest first under load. A request
names one in its `x-gateway-inference-objective` header. An objective is an InferenceObjective named as written, so
two pools in one namespace can't both have one called `interactive`.

### Prefill and decode

A model server with `disaggregation` splits into prefill pods, which read the prompt, and decode pods, which write the
answer, through a DisaggregatedSet from the leaderworkerset addon. llm-d's routing sidecar sits in front of each decode
pod, and the KV cache passes from prefill to decode over NIXL. Set the pool's scheduling to match:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: chat-pd
  namespace: ml
spec:
  components:
    - name: qwen-pd
      type: llm-d/v1alpha1/inference-pool
      properties:
        scheduling: prefill-decode
    - name: qwen-pd-servers
      type: llm-d/v1alpha1/model-server
      properties:
        pool: qwen-pd
        engine: simulator
        disaggregation:
          prefill:
            replicas: 2
          decode:
            replicas: 1
```

The simulator plays both roles, so the scheduling can be tried without GPUs. With `engine: vllm`, each role takes its
own `gpus`; vLLM's CPU build has no NIXL transfer, so it's refused.

### Across nodes

For a model too big for one node, `nodes` above 1 makes each replica a group of that many pods through a
LeaderWorkerSet: vLLM splits the model over each pod's GPUs (tensor parallelism) and over the group's pods (pipeline
parallelism). Only a group's leader is an endpoint of the pool.

### What the router may reach

Each component brings a NetworkPolicy. A pool's model servers take requests only from its endpoint picker's pod and,
in gateway mode, from the Gateway's namespace (`gatewayNamespace`); the pool's own pods reach each other, for the KV
cache and a group's ranks. A standalone endpoint picker takes requests on its proxy's port from anyone, and its metrics
from its own namespace.

## Upgrading

llm-d moves one minor at a time and never back: `vela addon upgrade llm-d` refuses a skipped minor and any downgrade.
The CRDs change with `version`; each pool changes when its `release` does, so upgrade the addon first, then the pools.

## Disabling

```shell
vela addon disable llm-d
```

KubeVela refuses while an Application still uses one of the addon's definitions. The CRDs, and every InferencePool and
InferenceObjective in them, are left behind, as other tools (KServe, a Gateway) may read them. Remove them by hand once
nothing does:

```shell
kubectl delete crd inferencepools.inference.networking.k8s.io inferenceobjectives.llm-d.ai inferencemodelrewrites.llm-d.ai
```
