---
title: Istio
---

The istio addon installs [Istio](https://istio.io), the service mesh: workloads in the mesh talk to each other over
mutual TLS without changing a line of code, and you say who may reach whom with policies rather than network rules.
Platform teams enable it once per cluster; application teams put a component in the mesh with a trait, and lock it
down with another.

It ships four definitions, the `v1alpha1` line of the `istio` crate, each with its own reference page linked from the
[addon's overview](/addons/catalog/istio/):

- `istio/v1alpha1/mesh`, a trait that puts a component's pods in the mesh, or keeps them out;
- `istio/v1alpha1/peer-authentication`, a component setting the mutual TLS a namespace or its workloads accept;
- `istio/v1alpha1/authorization-policy`, a trait saying who may reach the component;
- `istio/v1alpha1/waypoint`, a component running a waypoint, for HTTP rules in ambient mode.

Traffic into the cluster goes through the [gateway-api addon](/addons/catalog/gateway-api/)'s definitions, on a
Gateway of class `istio`: see [Ingress](#ingress).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable istio
```

This enables the gateway-api addon first, where it isn't enabled yet, for the Gateway API CRDs Istio's gateways and
waypoints are made of, then installs Istio `1.32.1` from Istio's chart repository, `https://blob.istio.io/istio-release/charts`,
into `istio-system`, on every cluster, or the ones `clusters` names. Each cluster gets a mesh of its own, with its own
root certificate. Check it is running:

```shell
vela status addon-istio -n vela-system
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.33 or later.

It installs four of Istio's charts, as Istio's own Helm guide does, each a Helm release of its own:

| Release | Chart | What it is |
| --- | --- | --- |
| `istio-base` | `base` | Istio's CRDs, and the validation webhook pointing at the default revision |
| `istiod-1-32` | `istiod` | The control plane, named for its revision (below) |
| `istio-cni` | `cni` | The node agent that redirects pods' traffic: ambient mode, or `cni=true` |
| `ztunnel` | `ztunnel` | Ambient mode's node proxy |

`istiod` creates the `istio` GatewayClass, and in ambient mode `istio-waypoint` too.

### Ambient or sidecar

`dataPlane` picks how workloads join the mesh:

| | `ambient` (the default) | `sidecar` |
| --- | --- | --- |
| On each node | ztunnel and the CNI agent | nothing |
| In each pod | nothing: pods join by label, without restarting for a sidecar | an Envoy sidecar |
| Mutual TLS, and who-may-call-whom rules | ztunnel | the sidecar |
| HTTP rules (methods, paths) | a [waypoint](#http-rules-and-waypoints) | the sidecar |

An ambient install still injects a sidecar where a pod asks for one, so ambient is the superset. Sidecar mode puts
nothing on the nodes, which some platforms prefer.

The CNI agent needs to know where the platform keeps its CNI configuration and plugins. On k3s, GKE, OpenShift,
MicroK8s and minikube, set `platform` to it; elsewhere leave it empty. A k3d cluster runs k3s, so it takes `k3s`:
Istio's own `k3d` profile looks for the plugins in `/bin`, where current k3s images no longer keep them, and pods then
never start.

```shell
vela addon enable istio platform=k3s
```

One value covers every cluster the addon installs on, so a fleet mixing platforms needs the addon on each group of
clusters separately, with `clusters`.

A switch from ambient to sidecar is refused while anything is still enrolled in ambient, since ztunnel and the CNI
agent go with it and those pods' traffic would go nowhere: take the `istio.io/dataplane-mode` label off them, restart
them, then switch.

### Installing with Flux or Argo CD

`installWith=flux` installs the four charts through Flux HelmReleases, each waiting for the one before it, and
`installWith=argo` as Argo CD Applications. Each needs its addon: fluxcd 4.0.0 or later, argocd 1.0.0 or later, which
the addon enables first. The fluxcd addon has a floor of its own, Kubernetes 1.35.2 when it installs Flux.

On Argo CD, base's and istiod's Applications ignore the two fields istiod writes into its validating webhooks once it's
running, their CA bundle and `failurePolicy`, so they settle Synced rather than Argo CD undoing istiod for good.

```shell
vela addon enable istio installWith=flux
```

## Putting workloads in the mesh

Give a component the `istio/v1alpha1/mesh` trait:

```yaml
traits:
  - type: istio/v1alpha1/mesh
```

In ambient mode that labels the component's pods `istio.io/dataplane-mode: ambient`, and ztunnel takes their traffic
from then on. On a sidecar install, set `mode: sidecar` on the trait; it can't read the addon's `dataPlane`, so match
it by hand. `mode: none` keeps a component out of a namespace that is otherwise in the mesh.

Istio's own labels work too, for a whole namespace at once:

```shell
kubectl label namespace shop istio.io/dataplane-mode=ambient   # ambient
kubectl label namespace shop istio-injection=enabled           # sidecar, from the default revision
```

The trait's status says what it asked for. Whether the pods are in the mesh shows in Istio itself:

```shell
istioctl ztunnel-config workloads | grep shop   # ambient: the pods listed with protocol HBONE
kubectl get pods -n shop                         # sidecar: 2/2 ready
```

## Mutual TLS

In the mesh, workloads talk mutual TLS to each other from the start. By default they still take plaintext from
anything outside the mesh (permissive). `meshMTLS=strict` refuses that across the whole mesh, with a PeerAuthentication
in Istio's root namespace:

```shell
vela addon enable istio meshMTLS=strict
```

For one namespace, or some of its workloads, use `istio/v1alpha1/peer-authentication` instead. With strict mTLS, a
caller outside the mesh, such as a pod in a namespace not enrolled, gets its connection reset.

## Authorization

`istio/v1alpha1/authorization-policy` says who may reach a component: by the caller's service account, namespace or
address, and by port. Once a component has an ALLOW policy, anything it doesn't allow is denied.

### HTTP rules and waypoints

In ambient mode, ztunnel sees connections, not requests, so it enforces who and which port, but not HTTP methods or
paths. For those, run a waypoint in the namespace with `istio/v1alpha1/waypoint`, send the component's traffic through
it with the mesh trait's `waypoint`, and enforce the policy there with `at: waypoint`. A policy with HTTP rules left at
the workload shows unhealthy, with Istio's reason. In sidecar mode the sidecar enforces everything and no waypoint is
needed.

## Ingress

Istio implements the Gateway API, so traffic from outside comes in through the gateway-api addon's definitions, on a
Gateway whose `gatewayClassName` is `istio`. Istio runs a proxy Deployment and Service for each such Gateway, named
`<gateway>-istio`:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: edge
  namespace: gateway-infra
spec:
  components:
    - name: edge
      type: gateway-api/v1alpha1/gateway
      properties:
        gatewayClassName: istio
        listeners:
          - name: http
            port: 80
            protocol: HTTP
            allowedNamespaces: All
```

Routes attach to it with `gateway-api/v1alpha1/http-route` (`gateway: edge`, `gatewayNamespace: gateway-infra`), as
they would to any implementation.

The [envoy-gateway addon](/addons/catalog/envoy-gateway/) can run beside it: each Gateway picks its controller by its
class, so `istio` and `envoy-gateway` Gateways each get their own proxies and neither touches the other's.

## Upgrades

Each Istio minor runs as a revision named for it: Istio 1.32 is revision `1-32`, its control plane `istiod-1-32`.

- A patch release (`version=1.32.2`) upgrades the revision in place.
- A new minor goes in beside the old one, never in place: set `canaryVersion` to it, move workloads across, then swap
  the two. [Canary upgrades](/addons/catalog/istio/canary-upgrades) walks through it.

`version` takes an exact release or a range within one minor, such as `~1.32.0`, which moves Istio on whenever a newer
patch is published. A range across minors is refused, as is a minor newer than the addon knows: a new addon release
brings each new minor.

## Monitoring

`monitoring=true` adds a ServiceMonitor for istiod and PodMonitors for every sidecar and gateway proxy and for ztunnel,
for the Prometheus operator, which the [prometheus addon](/addons/catalog/prometheus/) runs.

## Chart values

The parameters cover what most installs change. Anything else goes in `values`, keyed by chart release, and applied
over what the parameters set: `istio-base`, `istiod-1-32` (the release of the revision, so `istiod-1-31` for a 1.31
canary), `istio-cni` and `ztunnel`. Nothing checks them. Each chart's values are in its `values.yaml` for the release:
[base](https://github.com/istio/istio/blob/1.32.1/manifests/charts/base/values.yaml),
[istiod](https://github.com/istio/istio/blob/1.32.1/manifests/charts/istio-control/istio-discovery/values.yaml),
[cni](https://github.com/istio/istio/blob/1.32.1/manifests/charts/istio-cni/values.yaml) and
[ztunnel](https://github.com/istio/istio/blob/1.32.1/manifests/charts/ztunnel/values.yaml).

```shell
vela addon enable istio values.istiod-1-32.traceSampling=5
```

A key under an istiod release applies to that revision alone, so at a minor upgrade, move it to the new release's key.

## Already running Istio

The addon refuses to install beside an istiod it didn't install, on any cluster, before it changes anything: two
control planes would both inject sidecars and validate Istio's objects. The refusal names where the other came from
(a plain `helm install`, istioctl, or the addon's 1.0.2). Use that Istio with `chartInstall=false`, which installs the
definitions alone, or remove it first. [Already running Istio?](/addons/catalog/istio/already-running) covers the
other installers.

## Disabling

Before disabling, take workloads out of the mesh: remove the mesh trait or the namespace labels, and restart them.
Sidecars run on without a control plane only until their certificates expire, within a day, and ambient pods'
traffic goes to a ztunnel that is no longer there.

Disabling the addon then uninstalls the charts. It leaves:

- Istio's CRDs, and with them every Istio policy in the cluster, unless `keepCRDs=false`;
- the namespace `istio-system`;
- the Deployments and Services Istio made for Gateways and waypoints, which go with their Gateway objects;
- on Argo CD with `keepCRDs`, everything else in base's chart too, as Argo CD keeps that Application's objects to keep
  the CRDs: the `istiod-default-validator` webhook, which points at an istiod that is gone and refuses every write to
  Istio's objects until it's deleted, and the `istio-reader-service-account` ServiceAccount, which stops the addon
  being enabled again with `vela` or `flux` until it's deleted.

Clear what's left on each cluster, once nothing of yours is in the namespace:

```shell
kubectl delete validatingwebhookconfiguration istiod-default-validator --ignore-not-found
kubectl delete namespace istio-system
```

## From the istio addon 1.0.2

2.0.0 replaces 1.0.2, which installed Istio 1.11 and can no longer be enabled. No upgrade reaches Istio 1.32 from 1.11,
so it is a reinstall: see [Upgrading from 1.0.2](/addons/catalog/istio/upgrading#upgrading-from-102). 1.0.2's traits,
`istio-vs`, `istio-gateway` and `canary-traffic`, stay as they were, deprecated.

Users of the istio-gateway addon get its Gateway from the gateway-api addon now, with `gatewayClassName: istio`, as
in [Ingress](#ingress).
