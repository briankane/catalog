## Moving from the old OCM addons

`ocm` is a new addon, not a new version of `ocm-hub-control-plane` or `ocm-gateway-manager-addon`, so nothing upgrades
in place. The ocm addon refuses to enable while either old addon is enabled, and says which. Disable them first, in
this order.

### ocm-gateway-manager-addon

The old gateway manager registered each cluster with a cluster-admin token that lasted six months, readable on the hub,
and ran a cluster-gateway of its own in place of KubeVela's. Disable it first:

```shell
vela addon disable ocm-gateway-manager-addon
```

Disabling it deletes the APIService `v1alpha1.cluster.core.oam.dev`, which it had taken from KubeVela, so KubeVela
can't reach any cluster until its own chart puts the APIService back:

```shell
helm upgrade kubevela kubevela/vela-core -n vela-system --reuse-values
kubectl get apiservice v1alpha1.cluster.core.oam.dev -o jsonpath='{.spec.service}'
```

The service should be KubeVela's own cluster-gateway in `vela-system`. Then revoke the tokens it issued, which disabling
leaves behind: deleting each cluster's `cluster-gateway` ManagedServiceAccount has OCM delete the ServiceAccount on the
cluster, and every token with it.

```shell
kubectl get managedserviceaccounts -A --field-selector metadata.name=cluster-gateway
kubectl delete managedserviceaccounts -A --field-selector metadata.name=cluster-gateway
kubectl delete namespace open-cluster-management-credentials --ignore-not-found
```

On each cluster, check the old cluster-admin grant is gone:

```shell
kubectl get clusterrole open-cluster-management:cluster-gateway:default
```

If it is still there, delete it and its ClusterRoleBinding by hand.

### ocm-hub-control-plane

The old hub addon installed OCM 0.6, which can't be upgraded to OCM 1.4 in one step: the Placement, cluster set and
addon APIs it serves were removed in between. There is no takeover. Disable it, which removes its `ClusterManager`
first so OCM's operator can clean up behind it:

```shell
vela addon disable ocm-hub-control-plane
```

Then either install OCM 1.4 yourself, or let the addon install it, and join the clusters again with OCM 1.4's
klusterlet (`clusteradm join`, or the klusterlet chart):

```shell
vela addon enable ocm hubInstall=true bridge.kubevelaAuthentication=true
```

`vela cluster join --engine ocm` installs an OCM 0.5 klusterlet, so it can't join a cluster to an OCM 1.4 hub.

### Then enable ocm

Once neither old addon is enabled, follow [Install](/addons/catalog/ocm/#install). The clusters the old gateway manager
registered come back through the bridge, with the same names, a one-hour token each, and only the tenants you name.
Anything that relied on KubeVela acting as cluster-admin on a cluster now needs a tenant with the role it needs.
