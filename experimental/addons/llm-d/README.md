# llm-d

Serves large language models with [llm-d](https://llm-d.ai/): a pool of vLLM model servers behind llm-d's router,
whose endpoint picker sends each request to the server best placed to answer it, by load and prefix cache. The addon
installs the CRDs pools need, InferencePool from the Gateway API Inference Extension `v1.6.2` and llm-d's
InferenceObjective and InferenceModelRewrite, at llm-d `1.1.0` or `1.0.0`. Pools are Applications written with the
addon's `llm-d/v1alpha1` definitions: `inference-pool` and `model-server`.

It needs KubeVela 1.12 or later and Kubernetes 1.33 or later, and enables the leaderworkerset addon first, for model
servers across nodes and split into prefill and decode. With `gateway=envoy-gateway` it enables gateway-api and
envoy-gateway too.

## Install

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable llm-d
```

The CRDs install on the hub alone by default; name other clusters with `clusters`. Where KServe or another tool
already installed them, the enable is refused, naming it: use `crds=existing` to share them.

## Disable

```shell
vela addon disable llm-d
```

Refused while an Application uses the addon's definitions. The CRDs, and every pool in them, are left behind. See the
[guide](https://kubevela.io/addons/catalog/llm-d/) for the details.
