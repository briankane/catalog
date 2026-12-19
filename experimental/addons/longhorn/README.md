# longhorn

Installs [Longhorn](https://longhorn.io/) `1.13.1`, block storage on the cluster's own nodes: each volume kept as copies
on several nodes' disks, with snapshots, and backups to S3, NFS, SMB or Azure. StorageClasses, recurring jobs and extra
backup targets are Applications written with the addon's `longhorn/v1alpha1` definitions: `storage-class`,
`recurring-job` and `backup-target` components, and `volume` and `backup-policy` traits.

It needs KubeVela 1.12 or later and Kubernetes 1.34 or later (`version=~1.12.2` on 1.33), and installs through Flux, the
default, or Argo CD 3.3 or later, which run Longhorn's uninstall hook. Every node a volume attaches on needs
`open-iscsi`, and `nfs-common` for ReadWriteMany volumes.

## Install

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable longhorn
```

It installs on the hub alone by default; name other clusters with `clusters`. No StorageClass is the cluster's default
unless asked, so it sits beside rook-ceph. The UI is reached by port-forward, or through `ui.ingress` with a sign-in in
front of it, which is required.

## Disable

```shell
vela addon upgrade longhorn allowUninstall=true
vela addon disable longhorn
```

Refused while any Longhorn volume exists, or with `allowUninstall` off, as uninstalling deletes every volume. The
`longhorn-system` namespace, the CRDs and each node's data directory are left behind. See the
[guide](https://kubevela.io/addons/catalog/longhorn/guide) for the details.
