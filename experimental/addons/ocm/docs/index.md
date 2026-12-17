---
title: Open Cluster Management
---

The ocm addon brings the clusters joined to an [Open Cluster Management](https://open-cluster-management.io) (OCM) hub
into KubeVela. It uses the OCM hub already running on KubeVela's cluster, with the clusters already joined to it: there
is no join step. Each cluster an OCM Placement chooses is registered with KubeVela as it is chosen, and deregistered
when it leaves the choice or OCM.

No long-lived credential is involved. OCM's managed-serviceaccount mints each cluster a short-lived token, one hour by
default, and KubeVela reaches the cluster through the tunnel OCM's cluster-proxy agent opens from the cluster to the
hub, so the cluster's API needn't be reachable from the hub at all. On the cluster, KubeVela may only impersonate the
tenants you name, each bound to its role in its own namespaces, and the cluster can take that away for good.

It also gives Applications three definitions, the `v1alpha1` line of the `ocm` crate:

| Definition | Type | What it is |
| --- | --- | --- |
| [`ocm/v1alpha1/placement`](/addons/catalog/ocm/definitions/ocm-v1alpha1-placement) | Component | Chooses clusters with an OCM Placement |
| [`ocm/v1alpha1/deploy`](/addons/catalog/ocm/definitions/ocm-v1alpha1-deploy) | Workflow step | Deploys components to the clusters a Placement chose |
| [`ocm/v1alpha1/placement-decision`](/addons/catalog/ocm/definitions/ocm-v1alpha1-placement-decision) | Source | The clusters a Placement chose, for properties and `forEach` |

:::info
The addon is experimental. It needs KubeVela 1.12 or later, with the cluster-gateway `clusterProxy` chart values
described below, and OCM 1.4 or later. It replaces the old `ocm-hub-control-plane` and `ocm-gateway-manager-addon`
addons, which it refuses to run beside: see [Upgrading](/addons/catalog/ocm/upgrading).
:::

## Install

### Before you enable it

KubeVela must run with authentication on, so that each request reaches a cluster as the hub user who made it, and with
cluster-gateway's tunnel to cluster-proxy:

```shell
helm upgrade kubevela kubevela/vela-core -n vela-system --reuse-values \
  --set authentication.enabled=true \
  --set multicluster.clusterGateway.clusterProxy.enabled=true \
  --set multicluster.clusterGateway.clusterProxy.host=proxy-entrypoint.open-cluster-management-addon.svc
```

The host is the proxy server's frontend in the addon's `namespace`: change it with that parameter. cluster-gateway
starts before the addon fills its client certificate, and picks it up once it is there.

With authentication on, an addon's Application runs as the user who enabled it, with that user's groups left off. If
you enable addons as a user whose rights come from a group (`system:masters`, for one), bind that user by name too, or
the addon's install is refused:

```shell
kubectl create clusterrolebinding addon-enabler --clusterrole=cluster-admin --user=<your user>
```

### Enable it

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable ocm bridge.kubevelaAuthentication=true \
  'bridge.tenants[0].name=team-a' \
  'bridge.tenants[0].serviceAccountNamespaces[0]=team-a' \
  'bridge.tenants[0].users[0]=alice' \
  'bridge.tenants[0].namespaces[0]=team-a'
```

`bridge.kubevelaAuthentication=true` confirms KubeVela runs with authentication on: the addon refuses to start without
it. This installs managed-serviceaccount `0.12.0` and cluster-proxy `0.13.0` into `open-cluster-management-addon`, and
registers every cluster in OCM's `global` cluster set. Check the clusters came in:

```shell
vela cluster list
kubectl logs -n vela-system deploy/ocm-bridge
```

Before anything installs, the addon checks the hub: it refuses where no OCM hub runs, where the old OCM addons are
enabled, or where something other than KubeVela's own cluster-gateway serves KubeVela's cluster API.

### No hub yet

Where no OCM hub runs, the addon can install one, OCM's cluster-manager `1.4.0`, with no bootstrap token and no
placement debug server:

```shell
vela addon enable ocm hubInstall=true bridge.kubevelaAuthentication=true
```

`hubInstall` is refused where a hub already runs. Clusters join it however you join clusters to OCM (`clusteradm join`,
the klusterlet chart); the addon has no join step of its own.

### Parameters

| Parameter | Default | What it does |
| --- | --- | --- |
| `hubInstall` | `false` | Install OCM's cluster-manager. Refused while a hub runs |
| `hubVersion` | `1.4.0` | cluster-manager chart version, with `hubInstall`. 1.4.0 or later |
| `managedServiceAccountVersion` | `0.12.0` | managed-serviceaccount chart version. 0.12.0 or later |
| `version` | `0.13.0` | cluster-proxy chart version. 0.13.0 or later |
| `namespace` | `open-cluster-management-addon` | Where the controllers, the proxy server and the bridge's Placement run |
| `placement.clusterSets` | `["global"]` | Cluster sets to choose from |
| `placement.labels` | | Choose only clusters with all of these labels |
| `bridge.kubevelaAuthentication` | `false` | Confirms KubeVela runs with authentication on. Required |
| `bridge.hubName` | `hub` | This hub's name in every identity KubeVela acts as on a cluster |
| `bridge.tokenValidity` | `1h` | Each cluster's token lifetime, from `10m` to `24h` |
| `bridge.endpoint` | `ClusterProxy` | `ClusterProxy` reaches a cluster through the tunnel; `Direct` dials the address it joined OCM with |
| `bridge.tenants` | | Who on the hub may act on the clusters, and as what: [Tenants](#tenants) |
| `bridge.kubevelaServiceAccount` | `kubevela-vela-core` | KubeVela's controller ServiceAccount, for a release not named `kubevela` |
| `agentEgressCIDRs` | | Lock cluster-proxy's agent on each cluster to these address ranges: [Layer 4](#4-the-agent-on-the-cluster) |
| `interval` | `15` | How often, in seconds, the bridge looks for clusters to register or deregister |
| `replicas` | `1` | Hub replicas of each controller and the proxy server |
| `imageRegistry` | | A mirror of `quay.io/open-cluster-management` |
| `bridgeImage` | `alpine/k8s`, pinned | The bridge controller's image: it needs bash, kubectl and jq |

The addon also takes the shared `installWith`, `chartInstall`, `releaseName`, `chart` and `values` parameters: see
[Already running](/addons/catalog/ocm/already-running).

### Choosing the clusters

The addon's Placement, `kubevela-bridge` in the addon's namespace, chooses the clusters KubeVela registers, and
cluster-proxy installs its agent on the same ones. By default it takes every cluster in the `global` set. Narrow it by
set or label:

```shell
vela addon enable ocm bridge.kubevelaAuthentication=true 'placement.clusterSets[0]=edge' placement.labels.tier=prod
```

A cluster that joins OCM and matches is registered within `interval` seconds; one that stops matching, or leaves OCM,
is deregistered: its cluster Secret and its ManagedServiceAccount go, and with that ServiceAccount every token it was
issued stops working.

## Tenants

With authentication on, KubeVela sends each request to a cluster as the hub user, group or ServiceAccount that made it.
The addon maps those hub identities to one user per tenant on the clusters, `kubevela:hub:<hubName>:<tenant>`, and
binds that user to the tenant's role in its namespaces there:

```yaml
bridge:
  tenants:
    - name: team-a
      users: [alice]                       # hub users
      groups: [team-a-devs]                # hub groups
      serviceAccountNamespaces: [team-a]   # every ServiceAccount in hub namespace team-a, such as its Applications'
      namespaces: [team-a]                 # namespaces on each cluster, made there if missing
      role: edit                           # Kubernetes' edit, admin or view
```

On every cluster, team-a's requests act as `kubevela:hub:hub:team-a`, with `edit` in `team-a` and nothing else. A hub
user that matches no tenant can do nothing on a cluster: KubeVela may only impersonate tenants there. KubeVela's own
controller acts as `kubevela:hub:hub:kubevela`, which may read the cluster's API discovery and nothing more.

A tenant can't be given `default`, a `kube-*` namespace or one of OCM's, and can't be called `kubevela`. Two hubs that
share a cluster stay apart by `hubName`.

## How a cluster is registered

A small controller on the hub, `ocm-bridge` in `vela-system`, polls the Placement's decisions. For each cluster chosen
it:

1. writes the cluster's Secret in `vela-system`, the one KubeVela's cluster-gateway reads, labelled so it is the bridge's;
2. installs managed-serviceaccount's agent on the cluster and asks it for ServiceAccount `kubevela-bridge`, with a
   token lasting `bridge.tokenValidity`;
3. pushes the tenant RBAC to the cluster once ([below](#a-cluster-refuses-and-it-sticks));
4. copies the token OCM wrote on the hub into the cluster Secret, and again each time OCM mints a new one.

OCM mints a new token when a fifth of the old one's life is left, and the bridge copies it within `interval` seconds.
The old token keeps working until it expires, plus the one minute Kubernetes allows any token for clock skew, and is
refused after that.

KubeVela renders the controller's script, its configuration, RBAC and admission policy, and never a token: the token
moves from OCM's Secret to the cluster Secret inside the controller, and nothing KubeVela records (Application
revisions, resource trackers, workflow context, Helm releases, events) holds one.

### What the bridge may do on the hub

RBAC can't name what the bridge makes per cluster, so each grant is paired with a ValidatingAdmissionPolicy bound to
the bridge's ServiceAccount alone, `kubevela-ocm-bridge`:

| Resource | RBAC | The admission policy holds it to |
| --- | --- | --- |
| Secrets in `vela-system` | `create`, `patch`, `delete`. Never `get`, `list` or `watch` | Secrets labelled `ocm.addons.kubevela.io/bridge`, before and after the change; a cluster Secret holds a ServiceAccount token, never a client certificate; the proxy client Secret is `kubevela-cluster-proxy-client` |
| Secret `kubevela-bridge` in each cluster's namespace (OCM's token) | `get`, by name | |
| `proxy-client` and `proxy-server-ca` in the addon namespace | `get`, by name (with the `ClusterProxy` endpoint) | |
| ManagedServiceAccounts | `create`, `get`, `patch`, `delete` | name `kubevela-bridge`, a token lasting 24h at most |
| ManagedClusterAddOns | `create`, `get`, `delete` | `managed-serviceaccount` only, labelled as the bridge's |
| ManifestWorks | `create`, `get`, `delete` | name `kubevela-bridge-rbac`, orphaned on delete, holding only the impersonate-only roles, the tenant RoleBindings and Namespaces, and the agent egress policy, all under this hub's prefix |
| ManagedClusters | `get`, `list` | |
| PlacementDecisions in the addon namespace | `list` | |
| ConfigMaps in the addon namespace | `create`; `get`, `patch` on `ocm-bridge-record` | `ocm-bridge-record` only |

KubeVela's controller is also granted `get` and `list` on PlacementDecisions, for the `placement-decision` source.

### What it may do on a cluster

On each cluster, the ServiceAccount `kubevela-bridge` in `open-cluster-management-agent-addon` is bound to one
ClusterRole, `kubevela-bridge`, which aggregates the tenant roles. Each tenant role allows `impersonate` on one user,
`kubevela:hub:<hubName>:<tenant>`, and nothing else: no groups, no other users, no other verbs. The tenant users are
bound to `edit`, `admin` or `view` in their namespaces only.

### A cluster refuses, and it sticks

The RBAC is pushed once, through a ManifestWork that orphans what it applied and is deleted as soon as it has applied.
Nothing on the hub keeps reconciling it. What was pushed is recorded per cluster in `ocm-bridge-record`, and an entry
recorded is never pushed again.

So a cluster that wants none of it deletes the ClusterRoleBinding:

```shell
kubectl delete clusterrolebinding kubevela-bridge
```

From then on every request KubeVela sends it is refused, and the refusal survives the bridge's next passes, restarts,
addon upgrades, and the cluster leaving and rejoining the Placement. Deleting one tenant's role or RoleBinding takes
away that tenant alone. A tenant added later is a new request and is pushed once; with the binding gone, it binds
nothing. A cluster that leaves OCM and joins again, as a new ManagedCluster, is asked afresh.

KubeVela still lists a cluster that refused, and a deploy to it fails reading its API (`failed to get server groups`).
Take it out of the bridge's Placement, by a label or a cluster set, and KubeVela stops trying.

What a cluster can't stop this way is a hub administrator with ManifestWork rights pushing whatever they like by hand:
that is OCM's own trust model, and the addon doesn't change it.

## Proxy: hub-only traffic

cluster-proxy's tunnel is what lets KubeVela manage a cluster whose API the hub can't reach. It is also a path into
every cluster, so the addon locks it down in layers, each closing one threat:

| Layer | Threat | How | Checked by |
| --- | --- | --- | --- |
| 1. The cluster's API | Anyone on the network reaching the cluster's API | The cluster's API needn't be published: the agent dials out to the hub | A cluster whose API neither the hub nor the host could reach, managed through the tunnel alone |
| 2. The tunnel | A forged proxy server, or a forged agent | Mutual TLS: the agent trusts only the hub's proxy CA, and the proxy server accepts only agents and clients holding certificates that CA signed | The agent's certificate checked against the hub CA; a client with no certificate refused at the TLS handshake |
| 3. The hub's entry point | Another pod on the hub pushing traffic into the clusters | The frontend is a ClusterIP Service only; a NetworkPolicy admits only cluster-gateway's pods, on 8090 only; and a client certificate is required | A pod in another namespace refused a connection; with the policy removed, it reached TLS and was refused there; cluster-gateway's pods get through |
| 3b. The agents' hub identity | cluster-proxy's agents may port-forward to the proxy server, through a Role that gives them every verb on pods in the addon namespace | A ValidatingAdmissionPolicy, `kubevela-ocm-proxy-agents`, refuses their group any pod write there: port-forward still works | An agent identity creating and deleting pods refused; with the policy on Audit, allowed |
| 4. The agent on the cluster | The tunnel reaching anything on the cluster but its API server | No service proxy and no user server; the agent's ServiceAccount may only create TokenReviews; with `agentEgressCIDRs`, an egress NetworkPolicy on the agent's namespace admits only those ranges, and DNS | From the agent's namespace: the API server reached; the internet, kube-dns metrics and the kubelet not; a pod elsewhere reached the internet |
| 5. Identity | A request through the tunnel acting as anything but its tenant; a stolen token | Each request authenticates at the cluster's API with the cluster's own token and acts as its tenant; the token may only impersonate tenants and lasts an hour | A user in no tenant refused; another tenant's user forbidden in team-a; a rotated token refused once expired |

Layer 4's egress lock is pushed once, like the RBAC, so a cluster can lift it. Point `agentEgressCIDRs` at the hub's
API server and the cluster's own.

### What the layers don't close

cluster-proxy routes a request to whichever agent declared the cluster's name, and an agent declares its own names. Its
certificate proves it is a cluster-proxy agent, not which cluster it runs on, and all agents share one hub identity. So
someone who can run pods in cluster-proxy's namespace on one cluster can start an agent that claims another cluster's
name and receive that cluster's traffic, and with it the cluster's token, because cluster-gateway does not verify the
cluster's serving certificate through the tunnel. The closest defence available today:

- treat the right to run pods in `open-cluster-management-cluster-proxy` on any cluster as the right to reach every
  cluster, and grant it to no one;
- keep `bridge.tokenValidity` short, so a captured token is soon worthless.

The fix belongs upstream: cluster-gateway verifying the cluster's CA through the tunnel would refuse an impostor at the
TLS handshake, before a token is sent.

## Disabling

Deregister the clusters first, so the bridge takes away their Secrets and tokens while it still runs: narrow the
Placement to nothing, wait one `interval`, then disable.

```shell
vela addon enable ocm placement.labels.none=none   # with the rest of your parameters as before
kubectl logs -n vela-system deploy/ocm-bridge | grep deregistered
vela addon disable ocm
kubectl delete secret -n vela-system kubevela-cluster-proxy-client
```

That removes the bridge, cluster-proxy and its agents, managed-serviceaccount and the Placement, and leaves KubeVela
with none of these clusters. Disabled straight away instead, the bridge goes before it can clean up: the clusters'
Secrets and their ManagedServiceAccounts stay, KubeVela still lists the clusters, and their tokens stop working at the
end of their life, as nothing renews them.

What stays either way: the addon namespace, OCM's CRDs, cluster-gateway's proxy client Secret (delete it, as above),
and on each cluster the RBAC the bridge pushed, bound to a ServiceAccount that no longer exists, and the empty
`open-cluster-management-cluster-proxy` namespace.

A hub installed with `hubInstall` needs one more step before the disable: delete its ClusterManager and wait, so OCM's
operator, which goes with the addon, removes the hub's controllers and CRDs first.

```shell
kubectl delete clustermanager cluster-manager --wait
vela addon disable ocm
```

Disabled straight away, the operator is deleted alongside the ClusterManager and never runs its clean-up: the
ClusterManager stays, held by its `cluster-manager-cleanup` finalizer, and the hub's controllers keep running in
`open-cluster-management-hub`. Clear the finalizer and delete that namespace by hand.

## Known limitations

- The tunnel trusts a cluster's agent by name: see [What the layers don't close](#what-the-layers-dont-close).
- With authentication off, KubeVela sends every request as itself, so the addon refuses to start without
  `bridge.kubevelaAuthentication`.
- cluster-proxy's controller rewrites the proxy server's ServiceAccount, which has the same name as the chart's own.
  With `installWith=vela` the addon takes it back on each deploy; with Flux or Argo CD, the installer and the
  controller keep rewriting it.
- An Application with resources on a cluster that has since been deregistered, or that refused, can't finish
  deleting: KubeVela can't reach the cluster to delete them. `vela delete --force` refuses a crate type
  (`invalid resource name "ocm/v1alpha1/placement"`), so remove the Application's
  `app.oam.dev/resource-tracker-finalizer` by hand and clean up on the cluster.
- `ClusterGateway`'s `HEALTHY` column stays `false` for these clusters, as for any, unless cluster-gateway runs with
  its `HealthinessCheck` feature gate.
