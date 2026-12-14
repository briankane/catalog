---
title: Linkerd
---

The Linkerd addon installs the [Linkerd](https://linkerd.io) service mesh: a small Rust proxy beside each meshed pod
that gives every call between them mutual TLS, retries, per-route metrics and authorization, with no change to the
application. It gives application teams two traits, [`linkerd/v1alpha1/mesh`](#enrolling-an-application) and
[`linkerd/v1alpha1/authorization`](#who-may-call-a-port), each with its own reference page.

The two traits are the `v1alpha1` API line of the `linkerd` crate, so an Application names each in full, as
`linkerd/v1alpha1/mesh`; the installed definitions are `linkerd-v1alpha1-mesh` and `linkerd-v1alpha1-authorization`.

:::info
The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. It enables the cert-manager and gateway-api addons
first: cert-manager issues Linkerd's certificates, and Gateway API's routes are how the mesh routes traffic.
:::

## Edge releases

Linkerd's open source project publishes [edge releases](https://linkerd.io/releases/) only, roughly weekly; stable
releases come from Buoyant as Buoyant Enterprise for Linkerd (BEL). The addon installs edge, pinned: `version` takes an
edge chart version such as `2026.12.3` (that's `edge-26.12.3`), from `2026.6.3` on, and an upgrade moves forward only.
Read the release notes for the editions between before you upgrade, as edge releases can change behaviour.

To run BEL, or any Linkerd you install your own way, install it yourself and enable the addon with
`chartInstall=false`: you get the two traits and nothing else. The addon refuses to install over a BEL or a
`linkerd install` control plane rather than fight it; see [Already running Linkerd?](already-running.md).

## Install

```shell
vela addon enable linkerd
vela addon enable linkerd replicas=3 highAvailability=true
vela addon enable linkerd cni=true defaultInboundPolicy=all-authenticated
```

It installs the `linkerd-crds` and `linkerd-control-plane` charts, and `linkerd2-cni` with `cni=true`, into `linkerd`
on every cluster, or the ones `clusters` names. Change a setting later with `vela addon upgrade linkerd <key>=<value>`,
which keeps the others: `enable` replaces all of them.

| Parameter | What it does |
| --- | --- |
| `version` | The edge chart version |
| `defaultInboundPolicy` | What a meshed pod accepts on a port no authorization covers: `all-unauthenticated` (the default), `all-authenticated`, `cluster-unauthenticated`, `cluster-authenticated`, `deny` or `audit` |
| `cni` | The Linkerd CNI plugin sets up each pod's traffic redirection, instead of a privileged init container in every pod |
| `monitoring` | PodMonitors for the control plane and the proxies, for the prometheus addon |
| `replicas`, `highAvailability` | Replicas of each control plane Deployment; with `highAvailability`, Linkerd's HA settings (anti-affinity, disruption budgets, the webhooks failing closed), which need 2 or more replicas, and a node for each, as replicas of one component never share a node |
| `resources`, `proxyResources` | CPU and memory for the control plane, and for every proxy by default |
| `nodeSelector`, `tolerations`, `nodeAffinity`, `priorityClassName` | Where the control plane runs |
| `imageRegistry`, `imagePullSecrets` | A mirror for Linkerd's images |
| `trustAnchorSecret` | The trust anchor's Secret name, `linkerd-trust-anchor` |
| `values` | Overrides per chart, over everything above |

`values` takes a map per chart, as each chart reads it: see the values of
[linkerd-control-plane](https://github.com/linkerd/linkerd2/blob/main/charts/linkerd-control-plane/values.yaml),
[linkerd-crds](https://github.com/linkerd/linkerd2/blob/main/charts/linkerd-crds/values.yaml) and
[linkerd2-cni](https://github.com/linkerd/linkerd2/blob/main/charts/linkerd2-cni/values.yaml).

`installWith=flux` or `installWith=argo` installs the charts through Flux or Argo CD instead, enabling that addon first.

## The trust anchor

Every proxy's identity certificate chains to one root, the trust anchor. Two pods trust each other only if their
proxies share it, so it outlives any one install: the addon keeps it when it's disabled, and never replaces it.

On each cluster, the addon:

1. Copies the Secret `linkerd-trust-anchor` from `vela-system` into `linkerd`, if you made one there; or else
   generates a root (ECDSA P-256, ten years) in `linkerd` itself. Either way it's labelled to be kept.
2. Writes the ConfigMap `linkerd-identity-trust-roots`, which every proxy reads, from the anchor's certificate.
3. Has cert-manager issue the identity issuer from the anchor, a 48 hour intermediate renewed each day, and the
   certificates of Linkerd's three webhooks.

No key ever passes through KubeVela: the copy and the roots run as short Jobs on the cluster, and cert-manager signs
there too.

### Bring your own root

For one mesh across several clusters, or a root your security team holds, make the Secret before enabling:

```shell
kubectl create secret tls linkerd-trust-anchor -n vela-system --cert=ca.crt --key=ca.key
vela addon enable linkerd
```

The certificate must be a CA. With the external-secrets addon, `secretSource=external-secrets` reads the root from
your secret store instead, the same on every cluster:

```shell
vela addon enable linkerd secretSource=external-secrets secretStore.name=vault \
  trustAnchor.certificate.key=linkerd/trust-anchor trustAnchor.certificate.property=tls.crt \
  trustAnchor.privateKey.key=linkerd/trust-anchor trustAnchor.privateKey.property=tls.key
```

### Rotating the root

A new root must be trusted everywhere before anything is signed by it, so a rotation runs in steps, by hand, in
`linkerd` on each cluster. The addon never replaces a kept anchor itself.

1. Keep the current root as `linkerd-previous-anchor`, and trust both:

   ```shell
   kubectl get secret linkerd-trust-anchor -n linkerd -o jsonpath='{.data.tls\.crt}' | base64 -d > old.crt
   kubectl create secret generic linkerd-previous-anchor -n linkerd --from-file=tls.crt=old.crt
   cat new.crt old.crt > bundle.crt
   kubectl create configmap linkerd-identity-trust-roots -n linkerd --from-file=ca-bundle.crt=bundle.crt \
     --dry-run=client -o yaml | kubectl apply -f -
   ```

2. Restart your meshed workloads, so every proxy trusts both roots.
3. Put the new root in the anchor's Secret, and have cert-manager issue a new issuer from it:

   ```shell
   kubectl create secret tls linkerd-trust-anchor -n linkerd --cert=new.crt --key=new.key \
     --dry-run=client -o yaml | kubectl apply -f -
   kubectl cert-manager renew linkerd-identity-issuer -n linkerd
   ```

4. Restart your meshed workloads again, so each proxy gets a certificate from the new issuer.
5. Trust the new root alone: write `new.crt` to the ConfigMap as in step 1, and delete `linkerd-previous-anchor`.

While `linkerd-previous-anchor` is there, the addon's roots Job writes both roots whenever it runs, so an addon
upgrade mid-rotation keeps trusting the old one. Put the new root in `vela-system` (or your store) too, for the clusters
the addon reaches next.

The addon refuses to change `trustAnchorSecret` on an installed mesh, as that would swap the root in one step.

## Enrolling an application

```yaml
traits:
  - type: linkerd/v1alpha1/mesh
```

The trait sets `linkerd.io/inject: enabled` on the pod template, so the pods roll once and come back with a proxy;
calls between meshed pods then use mutual TLS, each side named by its service account. `inject: disabled` keeps a
component out of a meshed namespace. The trait also sets the proxy's resources, opaque ports (for protocols where the
server speaks first, such as MySQL or Redis) and ports that skip the proxy. It applies to Deployments, StatefulSets,
DaemonSets, Jobs and CronJobs, and to the kuberay addon's Ray clusters, head and workers alike. See
[`linkerd/v1alpha1/mesh`](definitions/linkerd-v1alpha1-mesh.md).

A whole namespace joins with the annotation `linkerd.io/inject: enabled` on the Namespace.

## Who may call a port

```yaml
traits:
  - type: linkerd/v1alpha1/mesh
  - type: linkerd/v1alpha1/authorization
    properties:
      ports:
        - port: 9898
          allow:
            serviceAccounts:
              - name: web
```

Each listed port becomes a Linkerd Server that refuses what no authorization lets in, and an authorization per kind of
caller: service accounts and namespaces (callers in the mesh, by identity) or networks (by address). An HTTP port can
take a rate limit too, past which callers get 429, and `openPaths`, paths any caller may use without an identity,
such as a health check from a controller outside the mesh. A port the trait doesn't list takes the default inbound
policy. See [`linkerd/v1alpha1/authorization`](definitions/linkerd-v1alpha1-authorization.md).

## Routing in the mesh

Linkerd routes with Gateway API: an `HTTPRoute` or `GRPCRoute` whose parent is a Service, rather than a Gateway, splits
or redirects the mesh's calls to that Service. This is Gateway API's mesh support (GAMMA):

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: api-split
  namespace: books
spec:
  parentRefs:
    - group: ""
      kind: Service
      name: api
      port: 9898
  rules:
    - backendRefs:
        - name: api
          port: 9898
          weight: 90
        - name: api-v2
          port: 9898
          weight: 10
```

Linkerd's policy controller marks the route `Accepted` on the Service. The gateway-api addon's route definitions take
a Gateway as their parent only, so for now write a mesh route as a plain object (a `k8s-objects` component).

## Gateways

A gateway's own pods (Envoy Gateway, Traefik, NGINX Gateway Fabric) join the mesh in ingress mode, with the pod
annotation `linkerd.io/inject: ingress`, so the proxy routes each request by its Host header rather than by the address
the gateway picked. Set it through the gateway addon's pod annotations. Traffic from the gateway to your services is
then mutual TLS, and the gateway's identity can be named in an authorization.

## Monitoring

`monitoring=true` adds PodMonitors for the control plane and every proxy, which the prometheus addon picks up. Each
proxy reports request volume, success and latency per route and per caller. Linkerd Viz, Linkerd's dashboard, is not
part of this version of the addon.

## Beside Istio

One cluster runs one mesh. The `mesh` trait conflicts with the istio addon's, as a pod in both would carry two proxies
redirecting each other's traffic. Across a fleet, each addon's `clusters` keeps them apart.

## Disabling

`vela addon disable linkerd` uninstalls the control plane. It leaves:

- the `linkerd` namespace, holding the trust anchor, and the ConfigMap `linkerd-identity-trust-roots`, so a later
  enable picks up the same root and existing proxies keep trusting each other;
- the Secrets cert-manager issued there (the identity issuer and the webhooks' certificates), as cert-manager leaves a
  certificate's Secret when the Certificate goes; a later enable renews them;
- Linkerd's CRDs, unless `keepCRDs=false`, and with them every Server and policy your Applications made;
- the proxies in your pods, until those pods restart. Remove the `mesh` traits first and let the pods roll, or meshed
  pods lose their identity when the control plane goes.

To remove Linkerd altogether, after disabling: `kubectl delete namespace linkerd`, then delete the CRDs ending in
`linkerd.io`.

## Already running Linkerd?

See [Already running Linkerd?](already-running.md) for a Linkerd installed by Helm, by the CLI, by Flux or Argo CD,
or as BEL.
