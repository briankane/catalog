---
title: Longhorn
---

The longhorn addon installs [Longhorn](https://longhorn.io/), block storage that runs on the cluster's own nodes. Each
volume is kept as copies on several nodes' disks, so a node can go without the data going with it, and Longhorn takes
snapshots, backs volumes up to S3, NFS, SMB or Azure, and restores them, on a schedule or by hand.

The addon installs Longhorn itself. The StorageClasses, recurring jobs and extra backup targets are Applications you
write with the addon's definitions, in `vela-system`, and an app's volumes come from its own components. The
definitions are the `v1alpha1` API line of the `longhorn` crate, so an Application names each one in full, as
`longhorn/v1alpha1/storage-class`; the installed definition is `longhorn-v1alpha1-storage-class`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named.

| Definition | Type | What it makes |
| --- | --- | --- |
| `longhorn/v1alpha1/storage-class` | Component | A StorageClass for Longhorn volumes, and optionally a VolumeSnapshotClass for their snapshots or backups |
| `longhorn/v1alpha1/recurring-job` | Component | A snapshot, backup, clean-up or trim on a cron schedule, for the volumes that name it or its group |
| `longhorn/v1alpha1/backup-target` | Component | A backup target besides the default one, which classes and jobs name |
| `longhorn/v1alpha1/volume` | Trait | A Longhorn claim for each entry, mounted into the workload's first container |
| `longhorn/v1alpha1/backup-policy` | Trait | Recurring-job labels on a component's claims |

Longhorn makes no StorageClass of its own here, and none of the definitions makes the cluster's default unless you
say so, so it sits beside another storage addon such as [rook-ceph](/addons/catalog/rook-ceph/) without taking its
claims.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable longhorn
```

This installs Longhorn `1.13.1` from its [chart](https://charts.longhorn.io) in the `longhorn-system` namespace, on
the hub, through a Flux HelmRelease: enabling longhorn enables the [fluxcd addon](/addons/catalog/fluxcd/) first.
Check it's running:

```shell
vela status addon-longhorn -n vela-system
```

The addon needs KubeVela 1.12 or later. Longhorn 1.13 needs Kubernetes 1.34 or later; on 1.33, install 1.12:

```shell
vela addon enable longhorn version=~1.12.2
```

`version` takes an exact release or a range within one minor. 1.12.2 is the oldest the addon installs.

### Flux or Argo CD, not vela

Longhorn uninstalls through a Helm pre-delete hook, a Job that removes what Longhorn made at run time, its admission
webhooks among them. KubeVela's own helmchart component never runs hooks, so without the Job those webhooks outlive
Longhorn and refuse every PVC and Node update in the cluster. So `installWith` is `flux`, the default, or `argo`:

```shell
vela addon enable longhorn installWith=argo
```

Argo CD runs a chart's pre-delete hook from 3.3, so before it installs anything, the addon reads Argo CD's application
controller in `argocd` and refuses an older one. The [argocd addon](/addons/catalog/argocd/) 1.0.0 installs Argo CD
3.6 by default. On Argo CD, the addon turns Longhorn's pre-upgrade checker off: Argo CD would run it on every sync,
first install included, which it fails.

### Nodes

Longhorn runs a manager on every node, privileged, with the node's disks and `/dev`, so the addon labels
`longhorn-system` for the `privileged` Pod Security level. Every node a volume attaches on needs:

| | For | On Ubuntu or Debian |
| --- | --- | --- |
| `open-iscsi`, with `iscsid` running | every V1 volume | `apt install open-iscsi && systemctl enable --now iscsid` |
| an NFSv4.1 client | ReadWriteMany volumes, and NFS backup targets | `apt install nfs-common` |
| `cryptsetup` and the `dm_crypt` module | encrypted volumes | `apt install cryptsetup`, then `modprobe dm_crypt` and `echo dm_crypt > /etc/modules-load.d/dm_crypt.conf` |
| ext4 or XFS under `dataPath` | where the copies are kept | |

open-iscsi 2.1.12 breaks volume attachment: use 2.1.11, or 2.1.13 or later. Longhorn's own
[`longhornctl check preflight`](https://longhorn.io/docs/latest/deploy/install/#using-the-longhorn-command-line-tool)
says what each node lacks. Nodes running in containers, as k3d's and kind's do, can't run Longhorn: longhorn-manager
exits without `iscsiadm`, and the release stalls on its install.

After the deploy, a check waits until the manager runs on every node it should and each node Longhorn knows is ready for
volumes, then names the first node that isn't, with what Longhorn says it lacks. A node lacking only `cryptsetup` or
`dm_crypt` passes, since only encrypted volumes need them:

```text
1 of 3 Longhorn nodes aren't ready, first node worker-2 (RequiredPackages: Missing packages: [open-iscsi]; if open-iscsi
is installed, it must not be 2.1.12, which breaks attachment (2.1.11 or 2.1.13 and later)). longhornctl check preflight
names what each node lacks: waiting for them
```

`tolerations` and `nodeSelector` place Longhorn's own pods and those it starts, its instance managers and CSI plugins.
Set them before any volume exists: Longhorn restarts its pods to apply them, which detaches every volume.

### Clusters

The addon installs Longhorn on the hub by default. `clusters` names the clusters to install it on in its place:

```shell
vela addon enable longhorn clusters='{storage-eu,storage-us}'
```

The definitions install on the hub, where Applications are written; their objects go where each Application's topology
sends them.

### CRDs

Longhorn's CRDs come with the chart, and stay when the addon is disabled: Flux is told to keep them, and Argo CD never
deletes a CRD. Every one of them is empty by then, as the uninstall deletes what was in them.

### The checks

Jobs from the `ghcr.io/kubevela/addon-migrate` image (`migration.image` names a mirror's copy) run on each cluster on
every install, upgrade and parameter change. They read, and never write.

- Before anything is applied, a check refuses a cluster where a Longhorn the addon can't take over already runs. One
  from a plain `helm install` named `longhorn` (or `releaseName`) in `longhorn-system` is taken over in place. See
  [Already running longhorn?](#already-running-longhorn).
- With `allowUninstall=true`, a check refuses while any Longhorn volume exists, naming the first five.
- With `installWith=argo`, a check refuses Argo CD older than 3.3.
- A check refuses a version older than the one Longhorn's settings record. They outlive a disable, so after one the
  addon can only come back at that version or later: longhorn-manager won't start on an older one.
- After the deploy, the node check above.

A check that refuses keeps retrying, so the addon waits, unhealthy, until what it found is put right.
`vela status addon-longhorn -n vela-system` names the check that's waiting, and its Job's log says why:

```shell
kubectl -n vela-system logs job/addon-longhorn-verify-1a2b3c4d5e
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/longhorn/parameters) page. Some to
know:

- `replicaCount` is the copies of a volume made without a StorageClass, such as from the UI; each storage class sets
  its own.
- `dataPath` is where each node keeps the copies, and `createDefaultDiskLabeledNodes=true` keeps them only on nodes
  labelled `node.longhorn.io/create-default-disk=true`.
- `backupTarget` is the default backup target, with its credentials named by Secret. See [Backups](#backups).
- `v2DataEngine` turns on Longhorn's V2 engine, on SPDK, beside V1. Every node then needs Linux 6.7 or later, hugepages
  and the NVMe over TCP modules, and Longhorn gives it a CPU core of its own; it's for those who know they want it.
- `monitoring=true` makes a ServiceMonitor for the prometheus addon.
- `resources` sizes the managers; `priorityClassName`, `imageRegistry` and `imagePullSecret` reach every Longhorn pod.
- `values` is merged over the chart's values, winning over the parameters. Nothing checks it, so use it at your own
  risk.

## Storage classes

The StorageClasses belong to the platform team: they're cluster-wide, and whoever writes one decides where every claim
on it keeps its data. So the `storage-class` component is refused outside `vela-system`, and so are `recurring-job` and
`backup-target`, which Longhorn keeps in `longhorn-system` and which take any volume that names them.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: longhorn-storage
  namespace: vela-system
spec:
  components:
    - name: nightly-backup
      type: longhorn/v1alpha1/recurring-job
      properties:
        cron: "0 2 * * *"
        retain: 14
    - name: longhorn
      type: longhorn/v1alpha1/storage-class
      properties:
        replicas: 3
        recurringJobs:
          - name: nightly-backup
        snapshotClass: {}
```

Every volume on the `longhorn` class then keeps three copies and is backed up each night, keeping fourteen, and
VolumeSnapshots of it go through the snapshot class. That last part needs the VolumeSnapshot CRDs and a snapshot
controller: the [snapshot-controller addon](/addons/catalog/snapshot-controller/).

A StorageClass's parameters can't change once it's made, so the API server refuses an update that changes them: name a
new class instead.

## Volumes

An app's claims come from the `volume` trait, on a component of its own Application, in its own namespace:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: db
      type: webservice
      properties:
        image: postgres:17
      traits:
        - type: longhorn/v1alpha1/volume
          properties:
            volumes:
              - name: db-data
                mountPath: /var/lib/postgresql/data
                storageClass: longhorn
                size: 20Gi
```

The trait is unhealthy until each claim is bound, so the component waits on its storage. ReadWriteMany volumes are
shared over NFS, through a share manager pod Longhorn starts for each. See the
[volume trait](/addons/catalog/longhorn/definitions/longhorn-v1alpha1-volume) for restoring from a snapshot and for how it differs from
KubeVela's own `storage` trait.

## Backups

Snapshots stay beside the volume, in the cluster. Backups go to a backup target outside it and outlive it. The addon's
`backupTarget` sets the default one:

```shell
kubectl -n longhorn-system create secret generic longhorn-backup-credentials \
  --from-literal=AWS_ACCESS_KEY_ID=... --from-literal=AWS_SECRET_ACCESS_KEY=...
vela addon enable longhorn backupTarget.url=s3://backups@us-east-1/longhorn \
  backupTarget.credentialSecret=longhorn-backup-credentials
```

The addon names the Secret and never reads it: no credential goes into the addon's Application, its revisions or
KubeVela's records. The `backup-target` component adds more targets, by name, for classes and recurring jobs to use.

## The UI

Longhorn's UI has no sign-in of its own, and anyone who reaches it can delete every volume. By default it's reached only
through a port-forward:

```shell
kubectl -n longhorn-system port-forward service/longhorn-frontend 8080:80
```

`ui.ingress` publishes it, and is refused unless exactly one sign-in sits in front of it: a basic-auth Secret, or an
oauth2-proxy.

```shell
htpasswd -nb admin "$PASSWORD" > users
kubectl -n longhorn-system create secret generic longhorn-ui-users --from-file=users
vela addon enable longhorn ui.ingress.host=longhorn.example.com ui.ingress.tlsSecret=longhorn-tls \
  ui.ingress.auth.basicAuthSecret=longhorn-ui-users
```

| `ui.ingress.controller` | How the sign-in is wired | basic-auth Secret key |
| --- | --- | --- |
| `traefik`, the default (k3s's own) | a Traefik Middleware the addon makes in `longhorn-system`, named in the Ingress's annotation | `users` |
| `nginx` (ingress-nginx) | ingress-nginx's `auth-*` annotations on the Ingress | `auth` |

With `auth.oauth2Proxy.url`, each request is checked with the proxy first; on ingress-nginx, `signinURL` is where a user
who isn't signed in goes.

## Upgrading

Longhorn upgrades one minor at a time, and never goes back: the addon refuses a version older than the last, a skipped
minor and a new major, and, after a disable, a version older than Longhorn's kept settings record. Its engine image moves with the managers, and each volume's engine is upgraded live by Longhorn,
or when it next attaches, as its `Concurrent Automatic Engine Upgrade Per Node Limit` setting says.

## Disabling

```shell
vela addon disable longhorn
```

Uninstalling Longhorn deletes every Longhorn volume and its data, so two things must be true first. No Longhorn volume
may exist, nor any PersistentVolume on Longhorn's driver. And `allowUninstall` must be on, which sets Longhorn's
`deleting-confirmation-flag`: without it the uninstall Job refuses, and the release is held. Turn it on once the volumes
are gone, with the other parameters you set:

```shell
vela addon upgrade longhorn allowUninstall=true
vela addon disable longhorn
```

`vela addon disable` itself refuses while an Application uses the definitions. Past that, KubeVela keeps the addon's
Application deleting, with nothing removed, and its status names what's left:

```text
failed to delete resource /ConfigMap/local/longhorn-system/longhorn-in-use: ... ValidatingAdmissionPolicy
'longhorn-in-use-volumes' with binding 'longhorn-in-use-volumes' denied request: Longhorn volume
longhorn-system/pvc-6c1d... exists: the longhorn addon would uninstall Longhorn, ...
```

Delete the claims and wait for their volumes to go, and the disable finishes on its own.

| Installed with | Disabling leaves |
| --- | --- |
| Flux | Flux uninstalls the release, running the uninstall Job first. The `longhorn-system` namespace and the CRDs stay, empty, and so does what Longhorn wrote on each node under `dataPath` |
| Argo CD | Argo CD runs the uninstall Job as a PreDelete hook, then deletes the chart's objects. The namespace, the CRDs and each node's `dataPath` stay, the same |

Once you won't enable the addon again:

```shell
kubectl delete namespace longhorn-system
kubectl get crd -o name | grep '\.longhorn\.io$' | xargs kubectl delete
```

and delete `dataPath` on each node.

## Already running longhorn?

See [Already running longhorn?](/addons/catalog/longhorn/already-running) for how the addon takes on an install it
didn't make.
