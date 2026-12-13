# metallb (experimental)

Gives `type: LoadBalancer` Services an address on clusters with no cloud load balancer, by installing
[MetalLB](https://metallb.io) from its own chart, with a component for address pools, a component for BGP peers and a
trait that gives a component a LoadBalancer Service of its own: `metallb/v1alpha1/address-pool`,
`metallb/v1alpha1/bgp-peer` and `metallb/v1alpha1/load-balancer`.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable metallb                                          # MetalLB chart 0.16.2 on the hub, FRR-K8s for BGP
vela addon enable metallb --clusters=local,edge-1                  # on named clusters
vela addon enable metallb bgpBackend=native                        # MetalLB's own BGP, no FRR-K8s
vela addon enable metallb loadBalancerClass=metallb.io/metallb     # beside servicelb or a cloud's load balancer
vela addon enable metallb chartInstall=false                       # the definitions alone, beside a MetalLB you run already
```

Then a pool, and a component that takes an address from it:

```yaml
components:
  - name: lb-pools
    type: metallb/v1alpha1/address-pool
    properties:
      addresses:
        - 192.168.10.240-192.168.10.247
  - name: storefront
    type: webservice
    properties:
      image: stefanprodan/podinfo:6.7.1
    traits:
      - type: metallb/v1alpha1/load-balancer
        properties:
          pool: lb-pools
          ports:
            - port: 80
              targetPort: 9898
```

MetalLB is for bare metal and on-prem VMs, not for clouds. It goes to the hub alone unless clusters are named, since
MetalLB, even with no pool, clears the address another load balancer gave a Service with no class. On k3s, disable
servicelb or set `loadBalancerClass`.

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. Disabling uninstalls MetalLB and keeps its CRDs, its
namespace and every pool, peer and advertisement in them.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/metallb/guide.
