The component runs a pool's model servers: vLLM on NVIDIA GPUs (`engine: vllm`), vLLM's CPU build (`vllm-cpu`), or
llm-d's inference simulator (`simulator`), which answers in vLLM's API and metrics with no model, for trying the router
out. `pool` names the `llm-d/v1alpha1/inference-pool` component whose endpoint picker sends them requests.

Its shape follows its fields:

| Fields | Makes |
| --- | --- |
| neither `nodes` nor `disaggregation` | A Deployment of `replicas` pods |
| `nodes` above 1 | A LeaderWorkerSet of `replicas` groups, each `nodes` pods, the model split across them |
| `disaggregation` | A DisaggregatedSet of prefill and decode roles, llm-d's routing sidecar in front of each decode pod |

The last two need the leaderworkerset addon, which llm-d enables. `model` says where vLLM loads the model from: a
Hugging Face id, a volume claim or an OCI image; see [Models](/addons/catalog/llm-d/models). A Hugging Face token and an API key are read
from Secrets you name, never written into the Application.

Some settings are refused rather than half applied: `gpus` on an engine without GPUs, a `vllm.tensorParallel` above
`gpus`, `trustRemoteCode` without the model named again in `trustRemoteCodeFor`, `disaggregation` on CPUs, and a model
in an image before Kubernetes 1.35.

A model server is a long-running service, not a batch job: a Kueue queue label on it would let Kueue hold or evict it
mid-traffic, so the component reports itself unhealthy while one is there.

A NetworkPolicy admits requests on port 8000 from the pool's endpoint picker alone and, with `gatewayNamespace`, from
the Gateway's proxies; the pool's own pods reach each other on any port.

The component is healthy once every replica, or both roles, are ready. Its message gives what it serves.

## Example

Two replicas of a small model on CPUs, each with a 4096-token context and 4GiB of KV cache:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: chat-cpu
  namespace: ml
spec:
  components:
    - name: qwen-cpu
      type: llm-d/v1alpha1/model-server
      properties:
        pool: qwen
        engine: vllm-cpu
        replicas: 2
        model:
          huggingFace:
            id: Qwen/Qwen2.5-0.5B-Instruct
        vllm:
          maxModelLen: 4096
          cpuKVCacheGiB: 4
        resources:
          cpu: "4"
          memory: 8Gi
```
