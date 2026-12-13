The component makes an `IPAddressPool`, the addresses MetalLB gives LoadBalancer Services, and with `announce` the
`L2Advertisement` or `BGPAdvertisement` that says how they reach the network, both named for the component. It needs
the [metallb addon](/addons/catalog/metallb/guide) on the component's cluster.

Both go to MetalLB's namespace, `metallb-system`, whatever the Application's, as MetalLB reads them nowhere else. Set
`namespace` to match when the addon runs MetalLB elsewhere. That makes a pool a platform object: keep pools in
Applications the platform team owns, such as one in `vela-system`.

`announce` picks the advertisement:

- `l2`, the default: the node holding a Service answers ARP (IPv4) or NDP (IPv6) for its address on the nodes' own
  network, so the addresses must be on that network, outside its DHCP range. `l2.interfaces` and `l2.nodeSelector`
  narrow which interfaces and nodes announce.
- `bgp`: every node announces the addresses to the routers [`bgp-peer`](/addons/catalog/metallb/definitions/metallb-v1alpha1-bgp-peer)
  names, so they can come from any range the routers accept. `bgp.peers` narrows the peers; `bgp.communities` and
  `bgp.localPref` tag the routes.
- `none`: the pool alone, for an `L2Advertisement` or `BGPAdvertisement` you write yourself that selects it.

A Service takes an address from any pool that serves it, unless it names one: the
[`load-balancer`](/addons/catalog/metallb/definitions/metallb-v1alpha1-load-balancer) trait's `pool`, or MetalLB's
`metallb.io/address-pool` annotation. `autoAssign: false` keeps a pool for Services that name it, and `allocation`
limits it to some namespaces or Services, or orders pools by priority.

## Status

Healthy once MetalLB's controller has loaded the pool, which it shows by writing the counts into its status. The
message says how many addresses are taken and how they're announced, `3 of 8 IPv4 addresses assigned, announced over
L2`, and says so when every one is. Until the controller loads it, the message points at `kubectl get
configurationstates -n metallb-system`, where MetalLB names what it refused. MetalLB's webhook refuses a pool that
overlaps another before it's made, and the Application's workflow fails with its message.

## Examples

The platform's pool for layer 2, in an Application of its own:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: lb-pools
  namespace: vela-system
spec:
  components:
    - name: lb-pools
      type: metallb/v1alpha1/address-pool
      properties:
        addresses:
          - 192.168.10.240-192.168.10.247
```

A pool kept for one team's namespace, given only to Services that ask for it:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: team-pool
  namespace: default
spec:
  components:
    - name: team-a
      type: metallb/v1alpha1/address-pool
      properties:
        addresses:
          - 192.168.10.248/29
        autoAssign: false
        allocation:
          namespaces:
            - team-a
```
