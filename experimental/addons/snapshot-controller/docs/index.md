---
title: Snapshot Controller
---

The snapshot-controller addon installs the Kubernetes VolumeSnapshot APIs and the one snapshot controller a cluster
needs, from the [piraeus chart](https://github.com/piraeusdatastore/helm-charts/tree/main/charts/snapshot-controller)
of [external-snapshotter](https://github.com/kubernetes-csi/external-snapshotter). With it, a CSI driver that takes
snapshots (Rook's, for one) can make a `VolumeSnapshot` of a claim and restore a new claim from it, and velero can back
volumes up as CSI snapshots.

Most storage addons need it, and enable it themselves: the rook-ceph addon does unless you tell it the cluster already
has one. Enable it by hand when you run a CSI driver that isn't an addon.

## Install

The addon is in the catalog's experimental registry, which the first command adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable snapshot-controller
```

That installs chart 5.4.1 (external-snapshotter v8.7.1) in `kube-system` on the hub: the six snapshot and group
snapshot CRDs, and the controller with two replicas, one of them standing by. It needs KubeVela 1.12 or later and
Kubernetes 1.33 or later. To install it on other clusters, name them, with the hub too if it needs it:

```shell
vela addon enable snapshot-controller --clusters=local,edge-1
```

A storage addon that depends on this one, enabled with `--clusters`, widens it to its own clusters.

## One controller per cluster

A cluster runs exactly one snapshot controller: two would race to bind the same snapshots. Some distributions ship
their own (RKE2's `rke2-snapshot-controller`, a cloud's CSI snapshot add-on, OpenShift), and k3s, kind and k3d ship
none. Before it installs anything, the addon checks every namespace for a Deployment running the controller's image
and refuses where it finds one it didn't install:

```
this cluster already runs a snapshot controller that the snapshot-controller addon didn't install:
Deployment kube-system/rke2-snapshot-controller. A cluster must run one. Nothing was changed.
```

On a cluster like that, leave this addon off. The storage addons take `snapshotController=existing` to use the one
that's there. A guard that refuses keeps retrying, so the addon waits, unhealthy, until what it found is gone.
`vela status addon-snapshot-controller -n vela-system` names the guard, such as `guard-1a2b3c4d5e is not healthy`, and
its Job's log on that cluster says why:

```shell
kubectl -n vela-system logs job/addon-snapshot-controller-guard-1a2b3c4d5e
```

[Already running](/addons/catalog/snapshot-controller/already-running) covers a chart installed with Helm, or by
another Flux or Argo CD.

## Using it

The addon makes no `VolumeSnapshotClass`: each CSI driver owns its own, as the rook-ceph addon's block pool and
filesystem components do. A snapshot of a claim, once a class exists:

```yaml
apiVersion: snapshot.storage.k8s.io/v1
kind: VolumeSnapshot
metadata:
  name: data-before-upgrade
  namespace: shop
spec:
  volumeSnapshotClassName: ceph-block
  source:
    persistentVolumeClaimName: data
```

For scheduled snapshots, use the velero addon's `scheduled-backup` trait with a class labelled
`velero.io/csi-volumesnapshot-class: "true"`.

## Values

The parameters set the few things people change: replicas, a disruption budget, a ServiceMonitor, and where the pods
run. Anything else in the chart is under `values`, applied over what the parameters set, such as the conversion
webhook for the group snapshot APIs; see the chart's
[values for 5.4.1](https://github.com/piraeusdatastore/helm-charts/blob/snapshot-controller-5.4.1/charts/snapshot-controller/values.yaml).
Every parameter is on the [parameters page](/addons/catalog/snapshot-controller/parameters).

## Disabling

Disabling is refused while any `VolumeSnapshotContent` exists on a cluster the addon runs on, as only the controller
clears their finalizers: the snapshots would be stuck deleting forever. `vela addon disable` returns, and the addon's
Application stays deleting with nothing removed, until the snapshots are gone:

```shell
kubectl get volumesnapshots -A
kubectl get volumesnapshotcontents
```

The refusal comes from a ValidatingAdmissionPolicy, `snapshot-controller-in-use`, over a marker ConfigMap the disable
deletes first. Delete the snapshots (or their contents, for ones with a `Retain` policy) and the disable carries on by
itself. A storage addon that depends on this one must be disabled first.

Once it finishes, the controller, its RBAC and the policy are gone. The six CRDs are left, on every installer, so
snapshots made since can't be lost with them; remove them by hand once nothing uses them:

```shell
kubectl delete crd volumesnapshotclasses.snapshot.storage.k8s.io volumesnapshots.snapshot.storage.k8s.io \
  volumesnapshotcontents.snapshot.storage.k8s.io volumegroupsnapshotclasses.groupsnapshot.storage.k8s.io \
  volumegroupsnapshotcontents.groupsnapshot.storage.k8s.io volumegroupsnapshots.groupsnapshot.storage.k8s.io
```
