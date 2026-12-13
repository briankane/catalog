The component makes a `BGPPeer`: a router MetalLB's speakers open a BGP session with, to announce the addresses of
pools with `announce: bgp`. It needs the [metallb addon](/addons/catalog/metallb/guide) on the component's cluster, and
the router set up to peer with each node's address, with `myASN` as the remote AS.

The peer goes to MetalLB's namespace, `metallb-system`, whatever the Application's, as MetalLB reads it nowhere else.
Set `namespace` to match when the addon runs MetalLB elsewhere.

`passwordSecret` names a Secret holding the session's MD5 password, never the password itself, so it never passes
through the Application. Make it in MetalLB's namespace, by hand or by GitOps:

```shell
kubectl create secret generic tor-a-bgp -n metallb-system --type=kubernetes.io/basic-auth --from-literal=password=<password>
```

`bfd` adds a `BFDProfile` named `<component>-bfd` beside the peer, so a dead link drops the session in under a second
rather than at the hold time. BFD needs the addon's default FRR-K8s backend: on `bgpBackend=native`, a peer with a BFD
profile stops the speakers loading any configuration, layer 2 pools included.

## Status

A `BGPPeer` has no status of its own, so the component is healthy once applied, and the message says who it peers
with. The session itself shows in `kubectl get bgpsessionstates -n metallb-system` with FRR-K8s (BGP `Established`, BFD
`Up`), or in the speakers' log with the native backend.

## Example

A top-of-rack router at `10.0.0.1`, with BFD, and a pool announced to it alone:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: edge-bgp
  namespace: vela-system
spec:
  components:
    - name: tor-a
      type: metallb/v1alpha1/bgp-peer
      properties:
        myASN: 64500
        peerASN: 64501
        peerAddress: 10.0.0.1
        bfd:
          receiveInterval: 300
          transmitInterval: 300
    - name: edge-bgp
      type: metallb/v1alpha1/address-pool
      properties:
        addresses:
          - 203.0.113.0/28
        announce: bgp
        bgp:
          peers:
            - tor-a
```
