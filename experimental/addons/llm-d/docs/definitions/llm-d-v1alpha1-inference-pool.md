The component makes an llm-d inference pool: an InferencePool selecting the pool's model servers, and llm-d's endpoint
picker, which chooses one of them for each request. It renders llm-d's router chart at its `release`,
`llm-d-router-standalone` or, with `mode: gateway`, `llm-d-router-gateway`, with the values its fields design and no
others. The model servers are `llm-d/v1alpha1/model-server` components naming this one as their `pool`.

A standalone pool has an Envoy proxy beside its endpoint picker and answers at `http://<name>-epp.<namespace>.svc/v1`.
In gateway mode it has no proxy and is the backend of an HTTPRoute on a Gateway that speaks the Gateway API Inference
Extension; see [Gateway mode](/addons/catalog/llm-d/gateway-mode).

`scheduling` picks how the endpoint picker chooses: `load-aware`, llm-d's default; `prefix-cache`, keeping requests
that share a prompt prefix on the server holding it; `random`; or `prefill-decode`, for model servers with
`disaggregation`. `objectives` give the traffic priorities, shed lowest first, that requests name in their
`x-gateway-inference-objective` header.

The endpoint picker requests 500m CPU and 512Mi, its proxy 200m and 256Mi, which serve a small pool; raise them with
`resources` under load. Its metrics are served without authentication, so reading them takes no cluster-wide role: a
NetworkPolicy admits them from the pool's namespace only.

The component is healthy once its endpoint picker is available and, in gateway mode, a Gateway has accepted the pool
and reached the endpoint picker. Its details give the mode, the scheduling and, standalone, the address.

## Example

A pool keeping shared prefixes on one server, with interactive traffic ahead of batch:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: assistant
  namespace: ml
spec:
  components:
    - name: assistant
      type: llm-d/v1alpha1/inference-pool
      properties:
        scheduling: prefix-cache
        objectives:
          - name: interactive
            priority: 10
          - name: batch
            priority: -1
```
