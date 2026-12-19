# snapshot-controller

Installs the Kubernetes VolumeSnapshot CRDs and the one snapshot controller a cluster needs, from the piraeus
[snapshot-controller chart](https://github.com/piraeusdatastore/helm-charts/tree/main/charts/snapshot-controller)
(external-snapshotter v8.7.1), so CSI drivers such as Rook's can take and restore volume snapshots.

It needs KubeVela 1.12 or later and Kubernetes 1.33 or later. Storage addons such as rook-ceph enable it themselves.

## Install

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable snapshot-controller
```

It installs on the hub alone by default; name other clusters with `--clusters`. It refuses to install where another
snapshot controller already runs (RKE2's, a cloud's): leave it off there, and give the storage addons
`snapshotController=existing`.

## Disable

```shell
vela addon disable snapshot-controller
```

Refused while any VolumeSnapshotContent exists, since only the controller clears their finalizers. The six CRDs are
left behind. See the [guide](https://kubevela.io/addons/catalog/snapshot-controller/guide) for the details.
