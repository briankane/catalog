---
title: vCluster
---

The vcluster addon gives Applications a component that makes a virtual Kubernetes cluster with
[vCluster](https://vcluster.com) and registers it with KubeVela, so the same Application, or any other, can deploy into
it by name. A virtual cluster has its own API server and its own objects, and runs as one pod in a namespace of a host
cluster, so it's cheap enough to make one per team, or one per pull request and throw it away when the pull request
closes.

The addon installs no controller. Each virtual cluster is a release of vCluster's own chart, made by the component, and
goes when the component does.

## Install

The addon is in the catalog's experimental registry, which the first command adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable vcluster
```

It installs one definition, `vcluster/v1alpha1/vcluster`, on the hub. It needs KubeVela 1.12 or later and Kubernetes
1.33 or later on the host cluster.

## A virtual cluster for a team

The platform team makes the virtual cluster from an Application in `vela-system`, and labels it:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: vcluster-payments
  namespace: vela-system
spec:
  components:
    - name: payments
      type: vcluster/v1alpha1/vcluster
      properties:
        kubernetesVersion: v1.35.12
        isolation: true
        quota: {cpu: "8", memory: 16Gi, pods: 50}
        namespaces: [payments]
        cluster:
          labels: {team: payments, env: dev}
          alias: Payments (dev)
```

This makes the namespace `vcluster-payments` on the hub, runs vCluster there with Kubernetes `v1.35.12`, fences it in
with a quota, a limit range, a network policy and Pod Security `baseline`, makes the `payments` namespace inside it, and
registers it as the cluster `payments`. `vela cluster list` shows it once it's ready:

```shell
vela status vcluster-payments -n vela-system
vela cluster list
```

The team's own Application then picks it by its labels, without knowing its name:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: payments-api
  namespace: payments
spec:
  components:
    - name: api
      type: webservice
      properties:
        image: ghcr.io/acme/payments-api:1.4.0
        ports: [{port: 8080, expose: true}]
  policies:
    - name: dev
      type: topology
      properties:
        clusterLabelSelector: {team: payments, env: dev}
        namespace: payments
```

KubeVela checks a namespace exists before it deploys into it, so the namespace an Application deploys to inside the
virtual cluster has to be there first: list it in `namespaces`, which vCluster makes as it starts.

For a preview environment per pull request, made and deleted by CI, see [Preview environments](/addons/catalog/vcluster/previews).

## How registration works

KubeVela records every object it applies, Secret data included, so the definition never renders a credential. It
renders the cluster Secret in `vela-system` with the cluster's name and address only. vCluster writes a token for a
`kubevela` ServiceAccount inside the virtual cluster into `vc-<name>-kubevela` in its own namespace, and a small script
moves the token and the virtual cluster's CA onto the cluster Secret, after checking the token reaches the API server.
cluster-gateway ignores the Secret until then, and always checks the virtual cluster's certificate.

The script runs as a container beside vCluster in its pod, as vCluster's own ServiceAccount, which may read and patch
that one cluster Secret and create none. It only writes to a cluster Secret this component made, so it never takes
over a cluster joined some other way. If the virtual cluster restarts without persistence, vCluster makes the
ServiceAccount again with a new token, and the script puts the new one in place within about a minute.

The token is `cluster-admin` inside the virtual cluster and has no access to the host. Deleting the component deletes
the cluster Secret, which takes the cluster out of KubeVela, along with the virtual cluster.

Only an Application in `vela-system` can register a virtual cluster: KubeVela 1.12 keeps `vela-system` for the system,
and the cluster Secret lives there. An Application elsewhere can still make a virtual cluster with `register: false`,
and people reach it with `vcluster connect`.

## A virtual cluster on another cluster

A virtual cluster can run on any cluster KubeVela manages: place the component there with a topology policy. To
register it, the hub has to reach its API server, so `expose` it:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: vcluster-eu
  namespace: vela-system
spec:
  components:
    - name: eu-dev
      type: vcluster/v1alpha1/vcluster
      properties:
        namespaces: [shop]
        expose: {type: LoadBalancer}
        cluster:
          labels: {region: eu}
  policies:
    - name: eu
      type: topology
      properties: {clusters: [eu-1]}
```

| `expose.type` | The hub reaches it at | `expose.host` |
| --- | --- | --- |
| `LoadBalancer` | the load balancer's address, read from the Service once it has one | optional: a DNS name or reserved address in front of it |
| `NodePort` | a node's address and the node port | required: a node address the hub can reach |
| `Ingress` | the Ingress's host, on 443 | required; the ingress controller must pass TLS through to the API server (ingress-nginx with `--enable-ssl-passthrough`) |

The API server's certificate is signed for `host`, and vCluster adds a load balancer's own address itself.

A spoke never writes to the hub, so the script runs on the hub instead, as a Deployment `vc-<cluster>-register` in
`vela-system`. It reads `vc-<name>-kubevela` and the Service through cluster-gateway, which reaches the spoke with the
spoke's join credential, the one `vela cluster join` stored. Nothing is made on the spoke for it.

What bounds the script is who can use cluster-gateway's proxy on the hub. Its ServiceAccount gets a ClusterRole
allowing `get` on `clustergateways/proxy` for that one spoke and nothing else: no writes, no other cluster. A `get`
through the proxy is any read on the spoke, though, with the join credential's rights, so the account can read
anything there, Secrets included. Treat a ServiceAccount token in `vela-system` accordingly; whoever can use one
can already do more than that.

Two things to know:

- **With `authentication.enabled`.** KubeVela's `authentication.enabled` turns on cluster-gateway's
  `ClientIdentityPenetration`, which makes cluster-gateway act as the caller on every request. The script then reads
  as its own ServiceAccount, which has no rights on the spoke, and waits with `forbidden` in its log. Grant it the one
  Secret and the Service there:

  ```yaml
  apiVersion: rbac.authorization.k8s.io/v1
  kind: Role
  metadata:
    name: vc-eu-dev-register
    namespace: vcluster-eu-dev
  rules:
    - apiGroups: [""]
      resources: [secrets]
      resourceNames: [vc-eu-dev-kubevela]
      verbs: [get]
    - apiGroups: [""]
      resources: [services]
      resourceNames: [eu-dev]
      verbs: [get]
  ---
  apiVersion: rbac.authorization.k8s.io/v1
  kind: RoleBinding
  metadata:
    name: vc-eu-dev-register
    namespace: vcluster-eu-dev
  roleRef: {apiGroup: rbac.authorization.k8s.io, kind: Role, name: vc-eu-dev-register}
  subjects:
    - {kind: ServiceAccount, name: vc-eu-dev-register, namespace: vela-system}
  ```

  Apply it on the spoke, or deploy it there from an Application with a topology policy. The script picks it up within
  30 seconds.
- **Health on a spoke.** KubeVela reads a component's objects from the cluster it runs on, so the component can't see
  the cluster Secret on the hub, and reports healthy once the virtual cluster is ready. The cluster appears in
  `vela cluster list` a few seconds later. `kubectl logs -n vela-system deploy/vc-<cluster>-register` says what it
  waits on.

## Connecting with kubectl

Without `expose`, `vcluster connect` port-forwards to the API server as usual:

```shell
vcluster connect payments -n vcluster-payments
```

It reads `vc-<name>`, which vCluster keeps as it always does.

## Settings

Each virtual cluster's settings are the component's parameters: see the
[definition's page](/addons/catalog/vcluster/definitions/vcluster-v1alpha1-vcluster). A few worth knowing:

- **`persistence.enabled`** (on by default) keeps the virtual cluster's state on a volume, which goes with the virtual
  cluster unless `persistence.keepOnDelete` is set. Off, the control plane runs as a Deployment on `emptyDir`, and the
  virtual cluster starts empty whenever its pod restarts: right for previews, where the Application puts everything
  back.
- **`kubernetesVersion`** is a tag such as `v1.35.12`, from v1.33.0, KubeVela's own floor. vCluster can't go back to an
  older Kubernetes once it has run a newer one.
- **`version`** is the vCluster chart version, `0.38.1` by default, `0.37.0` or later. A range within one minor,
  such as `~0.38.0`, upgrades the control plane whenever a newer chart in it is published.
- **`telemetry`** is on by default, as upstream has it: vCluster sends anonymous usage data to its makers. Set it to
  `false` to stop it.

### Chart values

`values` takes any of the chart's settings, applied over the parameters, as in
[vcluster.yaml](https://www.vcluster.com/docs/vcluster/configure/vcluster-yaml). High availability, for one, is
`values` in this version: in open source it means the chart's own etcd. `extraSANs`, `sidecarContainers` and
`addVolumes` are added to the addon's own rather than replacing them. Two settings are refused:
`exportKubeConfig`, which registration owns, and a database `dataSource`, since values are recorded in plain text
in the Application and the Helm release: use `controlPlane.backingStore.database.external.connector`, which names a
Secret.

## Deleting a virtual cluster

Deleting the component, or the Application, deletes the cluster Secret, the virtual cluster, its volume, and the
`vc-*` Secrets vCluster wrote, which it owns through its Service. KubeVela's garbage collection treats a cluster that's
no longer registered as gone, so the Applications that deployed into it delete cleanly, whichever goes first.

The namespace stays: Helm makes it on install, and KubeVela can't take over what it didn't make. Delete it yourself
once it's empty, or name an existing namespace with `namespace` and `createNamespace: false`.

An Application still targeting a deleted virtual cluster fails its next deploy with the cluster not found, loudly, in
its workflow status, and can be deleted as usual.

## Access

Making a virtual cluster needs the chart's ClusterRole and ClusterRoleBinding. KubeVela 1.12 lets an Application write
cluster-scoped kinds only from `vela-system`, from a namespace whose `app.oam.dev/allowed-cluster-scoped-types`
annotation lists them, or through the definition's own grant when the controller runs with
`--enable-definition-cluster-scoped-types`:

```shell
kubectl annotate namespace previews \
  app.oam.dev/allowed-cluster-scoped-types=ClusterRole.v1.rbac.authorization.k8s.io,ClusterRoleBinding.v1.rbac.authorization.k8s.io
```

Inside a registered virtual cluster, KubeVela acts as the `kubevela` ServiceAccount, `cluster-admin` there.

With KubeVela's `authentication.enabled`, KubeVela deploys as each Application's user instead, and a new virtual
cluster knows no one. The user needs two grants: `get` on `clustergateways/proxy` for the cluster's name on the hub,
as for any managed cluster, and a role inside the virtual cluster, made through its own API:

```shell
vcluster connect payments -n vcluster-payments -- \
  kubectl create rolebinding payments-team --clusterrole=admin --group=payments-team -n payments
```

Until then the deploy fails with the user named, `cannot get resource "deployments" ... in the namespace "payments"`.

## Disabling the addon

Disabling removes the definition. KubeVela refuses while an Application uses it; delete those Applications, which
deletes their virtual clusters, first.
