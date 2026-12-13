---
title: metallb
---

A `type: LoadBalancer` Service on a cloud gets an address from the cloud's load balancer. On bare metal, on VMs in your
own data centre, or on an edge box, nothing gives it one, and the Service sits at `<pending>` for good. The metallb addon
fixes that. It installs [MetalLB](https://metallb.io), from MetalLB's own chart, and MetalLB hands those Services
addresses from pools you give it, announcing each one to the network over layer 2 (ARP and NDP, on the nodes' own
network) or BGP (to your routers).

The addon ships three definitions so Applications can declare the lot:

- [`metallb/v1alpha1/address-pool`](/addons/catalog/metallb/definitions/metallb-v1alpha1-address-pool), a component for
  a pool of addresses and how it's announced;
- [`metallb/v1alpha1/bgp-peer`](/addons/catalog/metallb/definitions/metallb-v1alpha1-bgp-peer), a component for a router
  to announce to over BGP;
- [`metallb/v1alpha1/load-balancer`](/addons/catalog/metallb/definitions/metallb-v1alpha1-load-balancer), a trait that
  gives a component a LoadBalancer Service of its own and reports its address in the component's health.

## Where MetalLB works

MetalLB is for clusters with no load balancer of their own: bare metal, VMs on Proxmox, VMware or OpenStack (with port
security off for layer 2), k3s and kind on a lab network. It doesn't work on AWS, Azure, GCP or most other clouds, whose
networks drop the announcements; use the cloud's own load balancer there. See MetalLB's
[cloud compatibility](https://metallb.io/installation/clouds/) page.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable metallb
```

That installs MetalLB chart `0.16.2` (MetalLB `v0.16.2`) from `https://metallb.github.io/metallb` into the
`metallb-system` namespace on the hub cluster alone. Name the clusters it should go to with `clusters`:

```shell
vela addon enable metallb --clusters=local,edge-1
```

It stays off the other clusters unless named because MetalLB, even with no pool, takes over every LoadBalancer Service
with no class: on a cluster where something else, such as k3s's servicelb or a cloud's load balancer, gave a Service its
address, MetalLB clears it and the Service goes back to `<pending>`. Name only clusters where nothing else serves
LoadBalancer Services, or set `loadBalancerClass` (see [Beside another load balancer](#beside-another-load-balancer)).

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. It installs every chart from `0.16.0` on; the
default is exact, and a range such as `~0.16.0` stays within one 0.x minor, as each minor can break. An upgrade can move
forward by any amount, but never back: an older chart's CRDs would drop fields live pools use.

### Before you enable it

Three things on the cluster, each once:

1. **k3s and k3d run servicelb**, k3s's own load balancer, which fights MetalLB for every Service. Start k3s with
   `--disable servicelb` (`k3d cluster create --k3s-arg "--disable=servicelb@server:0"`), or keep it and set
   `loadBalancerClass`.
2. **kube-proxy in IPVS mode** needs `strictARP: true` in its configuration for layer 2, as
   [MetalLB's install guide](https://metallb.io/installation/#preparation) shows. iptables mode, the default, needs
   nothing.
3. **Pod Security.** The speakers and FRR-K8s run on the host network with `NET_RAW` and `NET_ADMIN`, which the
   `baseline` and `restricted` levels refuse. Stock clusters enforce neither, but where yours does, make the namespace
   ahead of the addon and let it run privileged pods:

   ```shell
   kubectl create namespace metallb-system
   kubectl label namespace metallb-system pod-security.kubernetes.io/enforce=privileged \
     pod-security.kubernetes.io/audit=privileged pod-security.kubernetes.io/warn=privileged
   ```

### BGP backend

`bgpBackend` picks what speaks BGP. `frr-k8s`, the default and MetalLB's own since 0.16, runs
[FRR-K8s](https://github.com/metallb/frr-k8s) beside the speakers: BFD, IPv6 and VRFs, at the cost of a second
DaemonSet on every node. `native` is MetalLB's own BGP, lighter, with no BFD. Layer 2 pools work the same on both, so a
cluster that never speaks BGP loses nothing on `native`.

```shell
vela addon enable metallb bgpBackend=native
```

Two costs to know before switching a running MetalLB to `native`. On the default installer it removes FRR-K8s's four
CRDs, and any `FRRConfiguration` you wrote by hand goes with them (MetalLB rewrites its own). And a native speaker with a
BFD profile on any peer loads no configuration at all, layer 2 pools included: addresses already given keep working, but
nothing new is announced until the profile goes. So take `bfd` off every `bgp-peer` first.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart through a Flux HelmRelease (it needs the fluxcd addon 4.0.0 or later), and
`installWith=argo` through an Argo CD Application (the argocd addon 1.0.0 or later). Either way the addon waits until
Flux or Argo CD has MetalLB up. Argo CD syncs server-side, so the CA bundles and webhook certificates MetalLB's
controller writes after the chart applies never show as drift.

### MetalLB already running

A MetalLB installed with plain Helm as release `metallb` in `metallb-system`, the way MetalLB's own guide does it, is
taken over in place: same objects, no restart. See [Already running metallb?](/addons/catalog/metallb/already-running)
for that, other release names, and releases Argo CD or Flux already manage.

A MetalLB installed from its manifests (`metallb-native.yaml` or `metallb-frr-k8s.yaml`) has no Helm release, and Helm
won't take over objects it didn't make, so the enable fails on the first one. Two ways on:

- **Keep it, and use the definitions alone.** `vela addon enable metallb chartInstall=false` installs the three
  definitions and nothing else. Your MetalLB keeps running as it is, and you keep upgrading it by hand.
- **Hand it to the addon.** This costs a short gap: while MetalLB is down, nothing answers for the addresses it gave,
  and Services lose traffic from outside until the addon's speakers start, a minute or so.
  1. Delete the manifests' workloads and their access, keeping the CRDs and your pools:
     `kubectl delete -f metallb-native.yaml --ignore-not-found --selector='!apiextensions.k8s.io/v1'` won't do it (a
     selector can't pick kinds), so delete the namespace's workloads and the cluster-wide roles by name:
     `kubectl delete daemonset,deployment,service,serviceaccount,role,rolebinding,secret,configmap --all -n metallb-system`
     and `kubectl delete clusterrole,clusterrolebinding,validatingwebhookconfiguration -l app=metallb`.
  2. Mark the CRDs for Helm, so the chart takes them over:
     `kubectl get crd -o name | grep metallb.io | xargs -I{} kubectl label {} app.kubernetes.io/managed-by=Helm`, then
     `kubectl get crd -o name | grep metallb.io | xargs -I{} kubectl annotate {} meta.helm.sh/release-name=metallb meta.helm.sh/release-namespace=metallb-system`.
  3. `vela addon enable metallb`, with `bgpBackend=native` if you ran `metallb-native.yaml`.

## Give Services addresses

A pool is platform work, so it lives in an Application of its own, here in `vela-system`. Whatever the Application's
namespace, the pool and its advertisement go to MetalLB's, the only one MetalLB reads them from:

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

For layer 2, take the addresses from the nodes' own network, outside its DHCP range. Once MetalLB has loaded the pool,
the component reports how many addresses are taken: `0 of 8 IPv4 addresses assigned, announced over L2`. Until then it
points at `kubectl get configurationstates -n metallb-system`, where MetalLB says what it didn't like. MetalLB's webhook
refuses a pool that overlaps another, and the Application's workflow fails with its message.

Any `type: LoadBalancer` Service now gets an address, from webservice's `exposeType: LoadBalancer` to a gateway's
Service. The `load-balancer` trait gives a component a Service of its own, with MetalLB's settings, and puts the address
in the component's health:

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

`storefront` is reachable at `192.168.10.240` on port 80, and its health says so: `Reachable at 192.168.10.240 on 80
(pool lb-pools)`. `checkout` and `payments` share `192.168.10.241` on different ports. Sharing needs the same
`sharedIP` key, and MetalLB only shares between `externalTrafficPolicy: Cluster` Services, or `Local` ones selecting the
same pods. See the trait's page for the rest.

To keep a Service you already have, add MetalLB's annotations to it instead: `metallb.io/address-pool` for the pool,
`metallb.io/loadBalancerIPs` for fixed addresses and `metallb.io/allow-shared-ip` for the sharing key, as
[MetalLB's usage guide](https://metallb.io/usage/) shows. The `expose` trait takes them in its `annotations`.

## Beside another load balancer

`loadBalancerClass` makes MetalLB serve only Services that name the class, and leave every other one to whatever served
it before:

```shell
vela addon enable metallb loadBalancerClass=metallb.io/metallb
```

Then give the same class to the `load-balancer` trait (its `loadBalancerClass`) or a Service's
`spec.loadBalancerClass`. Kubernetes skips a Service with a class when it asks the cloud, or k3s's servicelb, for an
address, so the two never meet. A Service's class can't change once it's made: delete and remake one to move it. If
MetalLB ran without a class first, Services it cleared keep `<pending>` until their own load balancer looks at them
again; on k3s, deleting the Service's `svclb-*` pod does it.

The trait's health names an address something else gave: `given by another load balancer, not MetalLB`.

## BGP

Layer 2 suits one network segment: one node answers for each address, and fails over in a few seconds. Across racks or
for real load spreading, announce over BGP instead: name the routers with
[`bgp-peer`](/addons/catalog/metallb/definitions/metallb-v1alpha1-bgp-peer), and set `announce: bgp` on the pool.
Every node then announces every address, and the routers spread traffic across them.

## Monitoring

`monitoring=true` adds ServiceMonitors for the controller, the speakers and FRR-K8s, and MetalLB's alerts: a pool
running low or out, a BGP session down, a configuration not loaded. It needs the Prometheus operator's CRDs, which the
[prometheus addon](/addons/catalog/prometheus/guide) brings.

## Chart values

`values` takes any of the chart's values, applied over what the parameters set; nothing checks them, so a misspelt key
is ignored. The reference is the chart's own
[values.yaml for 0.16.2](https://github.com/metallb/metallb/blob/v0.16.2/charts/metallb/values.yaml), with FRR-K8s's
under `frr-k8s:`. For instance, to run the speakers on some nodes alone:

```shell
vela addon enable metallb values.speaker.nodeSelector.metallb-speaker=true
```

## Pairs with

- **Gateways and ingress controllers** (envoy-gateway, traefik, istio, nginx-gateway-fabric, knative): each puts its
  proxy on a LoadBalancer Service, and MetalLB gives each its own address, where k3d's servicelb can give only one of
  them ports 80 and 443. Their `values` take MetalLB's annotations to pick a pool or a fixed address.
- **[external-dns](/addons/catalog/external-dns/guide)**: its `hostname` trait on a component with the `load-balancer`
  trait publishes a name for MetalLB's address.

## Disabling

`vela addon disable metallb` refuses while an Application uses one of the addon's definitions, and names them. Delete
those first, or disable with `--force`: their pools, peers and Services stay as they are, but they can't be updated
until the addon is back.

Disabling uninstalls MetalLB and removes the definitions. Every Service it served keeps its last address in its
status, with nothing answering for it. What stays:

| | vela (default) | flux | argo |
| --- | --- | --- | --- |
| MetalLB's CRDs, and every pool, peer and advertisement in them | kept with `keepCRDs` (the default); `keepCRDs=false` deletes them | kept with `keepCRDs`; `keepCRDs=false` deletes them | kept: Argo CD never deletes a CRD |
| The `metallb-system` namespace, empty but for those | kept | kept | kept |

To clear the lot, delete the Applications using the definitions, then:

```shell
kubectl delete namespace metallb-system
kubectl get crd -o name | grep metallb.io | xargs kubectl delete
```
