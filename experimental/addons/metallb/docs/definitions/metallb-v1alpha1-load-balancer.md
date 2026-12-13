The trait gives a component a `type: LoadBalancer` Service of its own, named `<component>-lb`, which MetalLB gives an
address. It needs the [metallb addon](/addons/catalog/metallb/guide) on the component's cluster, and a pool from
[`address-pool`](/addons/catalog/metallb/definitions/metallb-v1alpha1-address-pool) that serves the Service.

The Service sends traffic to the pods labelled `app.oam.dev/component: <component>`, which webservice and KubeVela's
other workloads put on their pods; `selector` picks others. `pool`, `ips` and `sharedIP` become MetalLB's annotations
on it:

- `pool` takes the address from that pool alone.
- `ips` asks for fixed addresses, one per family, from a pool's addresses.
- `sharedIP` lets Services with the same key share one address on different ports. MetalLB shares only between
  `externalTrafficPolicy: Cluster` Services, or `Local` ones selecting the same pods.

`externalTrafficPolicy: Local` sends traffic only to nodes running the pods, so they see the client's own address.
Where the addon sets `loadBalancerClass`, give the trait the same class, or MetalLB leaves the Service alone.

A component's own Service is untouched. To give an existing Service an address instead, such as webservice's with
`exposeType: LoadBalancer`, put MetalLB's annotations on it with the `expose` trait's `annotations`.

## Status

Healthy once the Service has an address. The message says where it's reachable, `Reachable at 192.168.10.240 on 80
(pool lb-pools)`, or why not yet: no pool serves the Service, or every pool is full, with `kubectl describe service`
for MetalLB's events. An address another load balancer gave, such as k3s's servicelb, is named as such: set
`loadBalancerClass` on the addon and the trait to have MetalLB serve it.

## Example

The storefront on a fixed address, keeping clients' addresses, and two components sharing another:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: default
spec:
  components:
    - name: storefront
      type: webservice
      properties:
        image: stefanprodan/podinfo:6.7.1
        ports:
          - port: 9898
      traits:
        - type: metallb/v1alpha1/load-balancer
          properties:
            pool: lb-pools
            ips:
              - 192.168.10.240
            externalTrafficPolicy: Local
            ports:
              - port: 80
                targetPort: 9898
    - name: checkout
      type: webservice
      properties:
        image: stefanprodan/podinfo:6.7.1
        ports:
          - port: 9898
      traits:
        - type: metallb/v1alpha1/load-balancer
          properties:
            pool: lb-pools
            ips:
              - 192.168.10.241
            sharedIP: shop-edge
            ports:
              - port: 443
                targetPort: 9898
    - name: payments
      type: webservice
      properties:
        image: stefanprodan/podinfo:6.7.1
        ports:
          - port: 9898
      traits:
        - type: metallb/v1alpha1/load-balancer
          properties:
            pool: lb-pools
            ips:
              - 192.168.10.241
            sharedIP: shop-edge
            ports:
              - port: 8443
                targetPort: 9898
```
