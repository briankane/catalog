The trait writes a CiliumNetworkPolicy named after the component, in the Application's namespace, over the component's
pods (by the `app.oam.dev/name` and `app.oam.dev/component` labels KubeVela gives them). Each ingress or egress rule
allows one kind of peer: other components of the app, pods by label, namespaces by name or label, Cilium's entities
(`world`, `cluster`, `kube-apiserver` and the rest), CIDRs or, going out, DNS names. A rule with ports and no peer
allows anyone on those ports.

## Example

A shop: the front end may call the API's read endpoints and kubevela.io, the API may reach Redis, and Redis takes
connections from the API alone.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: frontend
      type: webservice
      properties:
        image: stefanprodan/podinfo:6.9.2
        ports:
          - port: 9898
            expose: true
      traits:
        - type: cilium/v1alpha1/network-policy
          properties:
            egress:
              - to:
                  components: [api]
                ports:
                  - port: 9898
              - to:
                  fqdns:
                    - name: kubevela.io
                ports:
                  - port: 443
    - name: api
      type: webservice
      properties:
        image: stefanprodan/podinfo:6.9.2
        ports:
          - port: 9898
            expose: true
      traits:
        - type: cilium/v1alpha1/network-policy
          properties:
            ingress:
              - from:
                  components: [frontend]
                ports:
                  - port: 9898
                http:
                  - method: GET
                    path: /api/.*
            egress:
              - to:
                  components: [redis]
                ports:
                  - port: 6379
    - name: redis
      type: webservice
      properties:
        image: redis:7.4-alpine
        ports:
          - port: 6379
            expose: true
      traits:
        - type: cilium/v1alpha1/network-policy
          properties:
            ingress:
              - from:
                  components: [api]
                ports:
                  - port: 6379
```

A `GET /api/info` from the front end gets through; a `POST /api/echo` gets `403 Access denied` from Cilium's proxy;
anything from another namespace, and the front end's calls to any other host, are dropped. DNS still resolves for
all three, as `allowDNS` keeps it open.

## Status

Healthy once Cilium's operator has validated the policy, with a message saying what it allows, such as
`Accepted by Cilium: ingress from frontend on 9898 (GET /api/.*); egress to redis on 6379, and DNS`. A policy the
operator refuses is unhealthy, with Cilium's message. Until the operator writes its `Valid` condition, the policy
counts as healthy: the agents enforce it without waiting for that, and the operator's validation can be switched off.

The trait's status sees only the policy, never the pods: whether a given flow is allowed is Hubble's to show
(`hubble observe -n shop --verdict DROPPED`).

## Rules worth knowing

- Once a component has an ingress rule, Cilium drops anything coming in that no policy allows; the same for egress.
  `defaultDeny` changes that per direction: `false` makes the rules only add to what other policies allow, and `true`
  on a direction with no rules drops all of it.
- `http` rules send the rule's traffic through Cilium's Envoy proxy, which answers anything they don't match with
  `403`. They need TCP ports. Methods, paths and hosts are regular expressions matched against the whole value.
- DNS names (`fqdns`) are allowed by the addresses Cilium's DNS proxy sees them resolve to, so they need `allowDNS`,
  and a client that skips the cluster's DNS (a hard-coded address, its own resolver) gets dropped.
- An empty rule is refused: Cilium reads it as "deny everything in that direction", which `defaultDeny` says plainly.
