# ocm (experimental)

Brings the clusters joined to an [Open Cluster Management](https://open-cluster-management.io) hub into KubeVela. The
addon uses the OCM hub already running on KubeVela's cluster, with the clusters already joined to it, and registers each
one a Placement chooses: no join step, no long-lived credential. Each cluster gets a short-lived token from OCM's
managed-serviceaccount, and KubeVela reaches it through the tunnel cluster-proxy's agent opens, so the cluster's API
needn't be reachable from the hub. On the cluster, KubeVela may only impersonate its tenants' users, each bound to its
role in its own namespaces.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable ocm bridge.kubevelaAuthentication=true \
  'bridge.tenants[0].name=team-a' 'bridge.tenants[0].serviceAccountNamespaces[0]=team-a' 'bridge.tenants[0].namespaces[0]=team-a'
vela addon enable ocm hubInstall=true bridge.kubevelaAuthentication=true   # no hub yet: install one
```

KubeVela must run with `authentication.enabled=true` and, for the tunnel,
`multicluster.clusterGateway.clusterProxy.enabled=true` with
`multicluster.clusterGateway.clusterProxy.host=proxy-entrypoint.open-cluster-management-addon.svc`.

| Definition | Type | What it is |
| --- | --- | --- |
| `ocm/v1alpha1/placement` | Component | Chooses clusters with an OCM Placement |
| `ocm/v1alpha1/deploy` | Workflow step | Deploys components to the clusters a Placement chose |
| `ocm/v1alpha1/placement-decision` | Source | The clusters a Placement chose, for properties and `forEach` |

Moving from the old `ocm-hub-control-plane` and `ocm-gateway-manager-addon` addons: see `docs/upgrading.md`.
