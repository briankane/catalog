---
title: Karmada
---

The karmada addon runs a [Karmada](https://karmada.io) control plane on the hub, through the Karmada operator, and
registers it with KubeVela as a cluster of its own. An Application that deploys into that cluster hands its objects to
Karmada, and Karmada places them onto member clusters by name, label, region or spare capacity, divides replicas
between them, and moves them when a member fails.

KubeVela's own multi-cluster delivery already deploys to clusters by name or label. Karmada is for what it doesn't do:
replicas divided by what each member has room for, spread across regions or zones, and failover from one member to
another without a new revision of the Application.

## Install

The addon is in the catalog's experimental registry, which the first command adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable karmada
```

That installs the Karmada operator (chart v1.19.0, in `karmada-system`), a control plane named `karmada` at Karmada
1.19.2 with its etcd on an 8Gi claim, and the addon's registrar, which registers the control plane with KubeVela and
joins members. It needs KubeVela 1.12 or later and Kubernetes 1.33 or later on the hub. Karmada 1.17, 1.18 and 1.19
are supported; set `version` for an older one.

Once `vela addon status karmada` shows it running, the control plane is a KubeVela cluster:

```shell
vela cluster list
# NAME     ALIAS  CREDENTIAL_TYPE         ENDPOINT                                       ACCEPTED  LABELS
# local           Internal                -                                              true
# karmada         ServiceAccountToken     https://karmada-apiserver.karmada-system...    true
```

By default the control plane's API server is a ClusterIP Service, reachable only from the hub's pods. Members on
other networks reach it through a NodePort or a load balancer, and the host they use goes into its certificate:

```shell
vela addon enable karmada controlPlane.expose.type=LoadBalancer controlPlane.expose.host=karmada.example.com
```

## Join a member

Members join in pull mode: `karmada-agent` runs on the member and pulls its work from the control plane, so the hub
never holds a member's credentials. Joining takes two Applications, one on each side, and one copied Secret.

On the hub, grant the member and say which namespaces may place onto it:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: karmada-members
  namespace: vela-system
spec:
  components:
    - name: eu-west
      type: karmada/v1alpha1/member-grant
      properties:
        name: eu-west
        namespaces: [shop]
        labels:
          region: eu
```

The registrar issues a one-hour join token into `karmada-system/karmada-join-eu-west` on the hub. Copy it to the
member, as the member's own admin:

```shell
kubectl --context hub -n karmada-system get secret karmada-join-eu-west -o json \
  | jq '{apiVersion, kind, type, data, metadata: {name: "karmada-join", namespace: "karmada-system"}}' \
  | kubectl --context eu-west apply -f -
```

Then run the agent on the member, from an Application on that cluster (or from the hub, targeting it):

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: karmada-member
  namespace: vela-system
spec:
  components:
    - name: join
      type: karmada/v1alpha1/member
      properties:
        name: eu-west
        region: eu
```

The agent's register step trades the token for a 24 hour certificate, which the agent renews itself. The token is
used once, and deleted once the agent has registered. [Members](/addons/catalog/karmada/members) covers the rest: renewing, rejoining and
removing a member.

## Place an application

A component placed through Karmada deploys into the `karmada` cluster, with a `propagation` trait saying where it
goes from there:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: web
  namespace: shop
spec:
  components:
    - name: web
      type: webservice
      properties:
        image: nginx:1.27
      traits:
        - type: scaler
          properties:
            replicas: 6
        - type: karmada/v1alpha1/propagation
          properties:
            labelSelector:
              region: eu
            replicas:
              mode: divided
            failover:
              tolerationSeconds: 120
  policies:
    - name: through-karmada
      type: topology
      properties:
        clusters: [karmada]
        namespace: shop
```

Karmada divides the six replicas between the members labelled `region: eu`, by what each has room for, and moves them
off a member that stays unhealthy for two minutes. An `override` trait changes what one member gets, such as a
registry mirror. A namespace places only onto the members its grants name; Karmada refuses anything else.

## Propagate Applications

With `propagateApplications=true`, the control plane takes KubeVela Applications too, and places them whole onto
members that run KubeVela, which then deploy them. Karmada reports their health and status back through a resource
interpreter the addon ships: an Application is healthy once each member's KubeVela has run its latest spec and every
service in it is healthy.

```shell
vela addon enable karmada propagateApplications=true
```

An Application placed this way is duplicated onto each member, never divided.

## Use Karmada you already run

Where the hub already runs Karmada that the addon didn't install, enabling it is refused before anything changes.
Enable it with `chartInstall=false` for the definitions alone, or remove the other install first.
[Already running](/addons/catalog/karmada/already-running) says more.

## Upgrade

Set `version` one minor at a time: 1.17 to 1.18 to 1.19, never 1.17 to 1.19 and never down. The addon applies the new
operator CRDs, then the chart, then moves the control plane to the new images.

The operator makes the control plane's certificates once, valid for a year, and never renews them. The addon's checks
fail an upgrade or enable once fewer than 30 days are left, and `vela addon status karmada` shows the date. Renewing
them is a manual step on Karmada 1.19; the addon doesn't do it for you.

## Disable

Disabling is refused while any member is granted, since removing the control plane strands every member's agent. Delete
the grants and the members' agents first. Then:

```shell
vela addon disable karmada
```

The etcd claim and the `karmada-system` namespace stay, so the control plane's state survives a re-enable. Delete the
claim for a clean slate.

## Security

[Security](/addons/catalog/karmada/security) covers what the addon refuses and why: push mode, members' Secrets, placement
outside a namespace's grants, and how join tokens and certificates are handled.
