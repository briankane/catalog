---
title: Gateway mode
---

A standalone pool has its own Envoy proxy and its own address. In gateway mode the pool has no proxy: it's a backend
of an HTTPRoute on a shared Gateway, which asks the pool's endpoint picker where each request goes. One Gateway then
serves every pool, with the routing, TLS and policies it gives other services.

The Gateway must speak the Gateway API Inference Extension. Envoy Gateway does with Agent Router, from the
envoy-gateway addon; so do Istio, agentgateway and GKE's Gateway.

## Envoy Gateway from the addons

```shell
vela addon enable envoy-gateway aiGateway=true inferencePools=true
vela addon enable llm-d gateway=envoy-gateway
```

`gateway=envoy-gateway` makes llm-d depend on the gateway-api and envoy-gateway addons, which enable first if they
aren't already. A dependency can't be given parameters, so enable envoy-gateway yourself with `aiGateway` and
`inferencePools` first: without them its Gateways refuse InferencePool backends.

Then a Gateway, from the gateway-api addon's definitions, taking routes from every namespace:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: inference-gateway
  namespace: envoy-gateway-system
spec:
  components:
    - name: inference
      type: gateway-api/v1alpha1/gateway
      properties:
        gatewayClassName: envoy-gateway
        listeners:
          - name: http
            port: 80
            protocol: HTTP
            allowedNamespaces: All
```

## A pool behind it

The pool takes `mode: gateway`, and it and its model servers take the namespace the Gateway's proxies run in,
`envoy-gateway-system` for Envoy Gateway's, so only those reach them. The route names the pool as its backend:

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
      properties:
        mode: gateway
        gatewayNamespace: envoy-gateway-system
    - name: qwen-sim
      type: llm-d/v1alpha1/model-server
      properties:
        pool: qwen
        engine: simulator
        servedName: Qwen/Qwen2.5-0.5B-Instruct
        gatewayNamespace: envoy-gateway-system
    - name: qwen-route
      type: k8s-objects
      properties:
        objects:
          - apiVersion: gateway.networking.k8s.io/v1
            kind: HTTPRoute
            metadata:
              name: qwen
            spec:
              parentRefs:
                - name: inference
                  namespace: envoy-gateway-system
              rules:
                - matches:
                    - path:
                        type: PathPrefix
                        value: /
                  backendRefs:
                    - group: inference.networking.k8s.io
                      kind: InferencePool
                      name: qwen
                  timeouts:
                    request: 300s
```

The gateway-api addon's `http-route` trait sends to Services only, so the route is written out. The pool is healthy
once a Gateway has accepted it and reached its endpoint picker; until an HTTPRoute names it, its message says it's
waiting for one.

```shell
kubectl -n envoy-gateway-system port-forward svc/$(kubectl -n envoy-gateway-system get svc \
  -l gateway.envoyproxy.io/owning-gateway-name=inference -o name | cut -d/ -f2) 8080:80
curl -s localhost:8080/v1/chat/completions -H 'Content-Type: application/json' \
  -d '{"model": "Qwen/Qwen2.5-0.5B-Instruct", "messages": [{"role": "user", "content": "Hello"}]}'
```

Envoy Gateway set to run each Gateway's proxies in the Gateway's own namespace (its `GatewayNamespace` mode) needs
`gatewayNamespace` set to that namespace instead.

## A Gateway the cluster already runs

```shell
vela addon enable llm-d gateway=existing
```

No gateway addon is enabled. Set the pool's `provider` for Istio (`istio`) or GKE (`gke`), which need objects of their
own beside the pool; Envoy Gateway and agentgateway need none, the default.
