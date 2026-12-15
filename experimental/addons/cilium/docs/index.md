---
title: Cilium
---

The cilium addon gives Applications network policy over [Cilium](https://cilium.io/), the eBPF networking, security
and observability project. A trait says what may reach a component and what it may reach, by the other components in
the app, by namespace, by address and by DNS name, down to HTTP methods and paths; a component sets a baseline over
many namespaces at once. Each policy is owned by its Application, so it comes and goes with the component it guards.

The addon doesn't install Cilium. Cilium is the cluster's CNI, and a CNI comes with the cluster: without one the nodes
aren't Ready and nothing schedules, KubeVela included, and swapping a running cluster's CNI is a node by node
migration, not something an addon should do. So the addon adds definitions over the Cilium the cluster already runs,
and checks it's there before releasing them.

The addon's definitions are the `v1alpha1` API line of the `cilium` crate, so an Application names each one in full,
as `cilium/v1alpha1/network-policy`; the installed definition is `cilium-v1alpha1-network-policy`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each
has its own reference page, linked from the [addon's overview](/addons/catalog/cilium/).

## Before you enable it

The cluster needs Cilium 1.18 or later as its CNI, installed the way its platform does it:

- On a managed cluster, take the provider's Cilium option where it has one (GKE Dataplane V2, AKS with Azure CNI
  powered by Cilium), or install Cilium with Helm when the cluster is made, as
  [Cilium's installation guide](https://docs.cilium.io/en/stable/installation/k8s-install-helm/) shows for each.
- On k3s, start the server with flannel and its network policy controller off, then install Cilium with Helm, as
  [Cilium's k3s guide](https://docs.cilium.io/en/stable/installation/k3s/) shows:

  ```shell
  k3s server --flannel-backend=none --disable-network-policy
  helm install cilium cilium --repo https://helm.cilium.io --version 1.20.5 -n kube-system \
    --set ipam.operator.clusterPoolIPv4PodCIDRList=10.42.0.0/16 --set operator.replicas=1
  ```

Kube-proxy replacement isn't needed: both definitions work the same with it on or off. Hubble, Cilium's flow
observability, is on by default; its relay and UI are Cilium's own Helm values (`hubble.relay.enabled`,
`hubble.ui.enabled`), and are worth turning on, since they're how you see what a policy drops.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable cilium
```

Its workflow runs a check first, on the hub unless `clusters` names others: Cilium's policy CRDs are there, its agent
DaemonSet `cilium` runs in `ciliumNamespace` (`kube-system` unless you set it), and the agent's image is 1.18 or later.
Until all three hold, the check waits, saying what's missing, and the definitions stay pending, so nobody can use them
on a cluster without Cilium:

```shell
vela status addon-cilium -n vela-system
```

Install or fix Cilium and the check passes on its next try, and the addon finishes by itself, with no need to enable it
again. Agents that aren't all ready don't hold it up: a node being drained shouldn't block the addon.

The addon needs KubeVela 1.12 or later, and Kubernetes 1.33 or later, the oldest Cilium 1.20 supports.

### More than one cluster

`clusters` names the clusters the check reads; the definitions themselves always install on the hub. Name every
cluster you'll place policies on:

```shell
vela addon enable cilium clusters='{local,eu-1}'
```

Policies work on any cluster that runs Cilium 1.18 or later. On one that doesn't, an Application using
`cluster-policy` fails at dispatch with Kubernetes' own `no matches for kind "CiliumClusterwideNetworkPolicy"`, and
one using `network-policy` the same for `CiliumNetworkPolicy`. The check exists so you see that on the addon, before
anyone's Application does.

## A policy for each component

`cilium/v1alpha1/network-policy` writes a CiliumNetworkPolicy over the component's pods. Each rule names one kind of
peer, the ports it may use and, for HTTP, the requests:

```yaml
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
```

Once a component has an ingress rule, anything no rule allows in is dropped; the same goes for egress. DNS lookups
stay allowed while egress is limited (`allowDNS`), through Cilium's DNS proxy, which is also how DNS names in egress
rules work. The [network-policy page](/addons/catalog/cilium/definitions/cilium-v1alpha1-network-policy) has a whole
app, a front end, an API and Redis, each allowing only what it needs.

The trait's status is the policy's: healthy once Cilium's operator has validated it, saying what it allows, and
unhealthy with Cilium's own message when the operator refuses it.

## A baseline over many namespaces

`cilium/v1alpha1/cluster-policy` is a component writing a CiliumClusterwideNetworkPolicy: rules over every pod in the
namespaces it names or selects by label, or in every namespace. It's how a platform team sets a floor, such as "the
restricted namespaces take traffic only from each other", without touching anyone's Application. The
[cluster-policy page](/addons/catalog/cilium/definitions/cilium-v1alpha1-cluster-policy) shows one.

`kube-system` and `vela-system` are always left out unless `exemptNamespaces` says otherwise, so a baseline can't cut
the cluster's DNS, KubeVela's webhooks or an addon's upgrade off. A cluster-wide policy is cluster scoped, named after
the component, so keep the component out of reach of app teams and prefix its name with something of your own.

Cilium's policies add up: anything one policy allows is allowed, whichever policy it's in. So a baseline that denies
by default is a floor, and an app's own `network-policy` can still open what the app needs.

## Seeing what a policy drops

Hubble shows each flow with its verdict. With the `hubble` CLI and Hubble relay on:

```shell
cilium hubble port-forward &
hubble observe -n shop --verdict DROPPED
```

Each dropped flow names its source and destination, and `Policy denied`; a request an HTTP rule refused shows as
`403` from Cilium's proxy instead. Hubble UI (`kubectl -n kube-system port-forward svc/hubble-ui 12000:80`) draws the
namespace's service map, with dropped flows in red. Cilium's Prometheus metrics and Grafana dashboards are Cilium's
own Helm values (`prometheus.serviceMonitor.enabled`, `hubble.metrics`, `dashboards.enabled`); with the prometheus
addon, `hubble_drop_total` by pod shows drops per app.

## Beside other addons

- **Istio and Linkerd** run on Cilium as the CNI. A policy's L3 and L4 rules work on meshed pods, but HTTP rules don't
  see inside the meshes' mutual TLS: keep HTTP rules to the mesh's own authorization (istio's
  `istio/v1alpha1/authorization-policy`, linkerd's authorization) and use Cilium for who may connect and egress.
  Cilium's [Istio page](https://docs.cilium.io/en/stable/network/servicemesh/istio/) lists the Helm values Istio needs
  beside it.
- **Gateway API**: Cilium can be a Gateway API implementation itself, class `cilium`, with the gateway-api addon's
  `gateway` component. It needs Cilium's `gatewayAPI.enabled` and kube-proxy replacement, and Cilium reads the Gateway
  API CRDs only when it starts, so restart its operator after enabling gateway-api. Cilium documents the Gateway API
  version it supports on its [Gateway API page](https://docs.cilium.io/en/stable/network/servicemesh/gateway-api/gateway-api/).
  Other gateways (envoy-gateway, traefik, nginx-gateway-fabric) are pods like any other: allow them into an app with a
  `pods` peer in their namespace.
- **MetalLB**: Cilium's LoadBalancer IP management does the same job, and hands out nothing until you give it a pool,
  so MetalLB works beside it. With both, set `loadBalancerClass` on each Service.

## Disabling

```shell
vela addon disable cilium
```

Disabling is refused while an Application still uses one of the addon's definitions: delete those first, and their
policies go with them. It removes the definitions and the check step, and nothing of Cilium's: Cilium, its CRDs and
Hubble stay as the cluster's install left them.

`--force` disables it anyway, and leaves the Applications' policies behind as plain Cilium objects, still enforced.
A forgotten default deny is the one that bites, so list what's left on each cluster before forcing it:

```shell
kubectl get ciliumnetworkpolicies -A -l app.oam.dev/name
kubectl get ciliumclusterwidenetworkpolicies -l app.oam.dev/name
```
