---
title: KubeVirt
---

The kubevirt addon installs [KubeVirt](https://kubevirt.io/), which runs virtual machines on Kubernetes beside your
containers, and the [Containerized Data Importer](https://github.com/kubevirt/containerized-data-importer) (CDI),
which imports disk images into PersistentVolumeClaims for them. A VM is a pod with a QEMU process in it: it's
scheduled, networked and stored like any other workload, and an Application can hold VMs and containers side by side.

The addon's definitions are the `v1alpha1` API line of the `kubevirt` crate, so an Application names each one in full,
as `kubevirt/v1alpha1/vm`; the installed definition is `kubevirt-v1alpha1-vm`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each
has its own reference page, linked from the [addon's overview](/addons/catalog/kubevirt/).

| Definition | Type | What it makes |
| --- | --- | --- |
| `kubevirt/v1alpha1/vm` | Component | A VirtualMachine, sized by an instancetype or CPU and memory, booting from a container image, a golden image, an import or a claim |
| `kubevirt/v1alpha1/data-volume` | Component | A DataVolume: a claim CDI fills from a registry, a URL, another claim or an upload |
| `kubevirt/v1alpha1/golden-image` | Component | A DataImportCron that keeps an image current, as a DataSource for VMs to clone |
| `kubevirt/v1alpha1/expose` | Trait | A Service in front of a VM: SSH, RDP or the guest's own ports |

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kubevirt
```

This installs KubeVirt `1.10.0` and CDI `1.67.0` on the hub. KubeVirt and CDI have no Helm chart: each ships an
operator and a custom resource that tells it what to run. The addon applies both operators as their releases ship
them, then a `KubeVirt` and a `CDI` resource made from its parameters, and the operators do the rest: KubeVirt's
control plane in `kubevirt`, CDI's in `cdi`. Check it is running:

```shell
vela status addon-kubevirt -n vela-system
```

The addon reports healthy only once KubeVirt is deployed, CDI is available, and a node can run VMs, which takes a few
minutes on a first install. See [The checks](#the-checks).

The addon needs KubeVela 1.12 or later. Its definitions install on Kubernetes 1.33 or later; KubeVirt itself needs 1.34
or later. `version` is `1.10.0` (with CDI `1.67.0`) or `1.9.1` (with CDI `1.66.1`): the operators are part of the
addon, so a newer KubeVirt comes with a newer addon version.

### Nodes with /dev/kvm

A VM runs at full speed only on a node with hardware virtualisation, which Linux offers as `/dev/kvm`: bare metal, or a
cloud VM with nested virtualisation switched on. Without it KubeVirt can still run VMs under QEMU's software emulation,
many times slower: fine for kind, k3d and CI, never for production. `emulation=true` allows it, on every node without
`/dev/kvm`; nodes with it still use it.

```shell
vela addon enable kubevirt emulation=true replicas=1   # a one-node test cluster, such as k3d
```

`vmNodes` keeps VMs, and KubeVirt's per-node handler, to the nodes with these labels, where only some nodes have
`/dev/kvm`:

```shell
vela addon enable kubevirt vmNodes.nodeSelector.kvm=true
```

### Clusters

The addon installs KubeVirt on the hub by default. `clusters` names the clusters to install it on in place of the hub,
so it can go to the clusters with the hardware for it and stay off the hub:

```shell
vela addon enable kubevirt clusters='{metal-eu,metal-us}'
```

The definitions install on the hub, where Applications are written. An Application's VMs still need a topology policy
that sends them to a cluster with KubeVirt; labelling those clusters keeps the policy from naming them one by one:

```shell
vela cluster labels add metal-eu kubevirt=true
vela cluster labels add metal-us kubevirt=true
```

```yaml
policies:
  - name: kubevirt-clusters
    type: topology
    properties:
      clusterLabelSelector:
        kubevirt: "true"
```

### CRDs

KubeVirt's and CDI's CRDs come from their releases, not from the addon: the `kubevirts` CRD alone is 320 KiB, more than
an Application can carry. A Job on each cluster downloads the release's operator manifest from GitHub and applies its
CRD, server-side, before the operator starts; the operators then add the rest of their CRDs themselves. A cluster that
can't reach GitHub needs `manifestsURL` set to a mirror holding the same `v<version>/kubevirt-operator.yaml` and
`v<version>/cdi-operator.yaml` layout, and `imageRegistry` to a registry mirroring `quay.io/kubevirt`.

### The checks

Two Jobs run on each cluster on every install, upgrade and parameter change, from the `ghcr.io/kubevela/addon-migrate`
image (`migration.image` names a mirror's copy). They read, and never write.

- Before anything is applied, a check refuses a cluster where an operator the addon didn't install already runs
  KubeVirt or CDI, such as one from `kubectl apply` or OpenShift Virtualization: two operators would fight over the same
  objects. Nothing is changed. See [Already running KubeVirt?](#already-running-kubevirt).
- After the deploy, a check waits until KubeVirt is deployed and CDI is available, then refuses a cluster where no node
  offers `/dev/kvm`, unless `emulation` is on, as no VM could start there. KubeVirt is installed either way: set
  `emulation=true`, or take the cluster out of `clusters`.

A check that refuses keeps retrying, so the addon waits, unhealthy, until what it found is put right: set
`emulation=true`, and the next try passes. `vela status addon-kubevirt -n vela-system` names the check that's waiting,
such as `verify-1a2b3c4d5e is not healthy`, and its Job's log on that cluster says why:

```shell
kubectl -n vela-system logs job/addon-kubevirt-verify-1a2b3c4d5e
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/kubevirt/parameters) page. Some to
know:

- `cdi=false` leaves CDI out, where it comes from elsewhere. `boot.dataSource`, `boot.import`, `disks`,
  `data-volume` and `golden-image` all need it.
- `commonInstancetypes` installs KubeVirt's common instancetypes (`u1.nano` to `u1.8xlarge`, `cx1`, `m1` and the
  rest) and preferences (`fedora`, `ubuntu`, `cirros`, `windows.11` and the rest), on by default.
- `replicas` runs each control-plane component that many times, 2 by default. Use 1 on a one-node cluster.
- `featureGates` switches KubeVirt's feature gates on or off by name, such as `Snapshot` or `VSOCK`.
- `roleAggregation` gives Kubernetes' own `admin`, `edit` and `view` roles KubeVirt's and CDI's permissions, so anyone
  who may edit a namespace may run VMs in it and open their consoles, on by default. Off, bind KubeVirt's
  `kubevirt.io:admin`, `kubevirt.io:edit` and `kubevirt.io:view` roles yourself.
- `monitoring=true` has KubeVirt and CDI make ServiceMonitors and alert rules for the prometheus addon.
- `nodeSelector`, `tolerations` and `affinity` place the operators and both control planes.
- `overrides.kubevirt` and `overrides.cdi` are merged over each custom resource's `spec`, winning over the parameters,
  for anything they don't cover: KubeVirt's live migration limits, certificate rotation, or `customizeComponents`.
  Nothing checks them against KubeVirt's API, so use them at your own risk.

```shell
vela addon enable kubevirt overrides.kubevirt.configuration.migrations.parallelMigrationsPerCluster=2
```

## VMs

An Application with a VM, from a container disk, with SSH on a node port:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: cirros
  namespace: vms
spec:
  components:
    - name: cirros
      type: kubevirt/v1alpha1/vm
      properties:
        size:
          instancetype:
            name: u1.nano
        preference:
          name: cirros
        boot:
          containerDisk:
            image: quay.io/kubevirt/cirros-container-disk-demo:v1.10.0
      traits:
        - type: kubevirt/v1alpha1/expose
          properties:
            type: NodePort
            ports:
              - port: 22
```

A container disk is read fresh at every start, so nothing written to it survives a restart. A VM that keeps its disk
boots from a golden image instead. Here a platform team keeps Fedora current in a namespace of images, and a VM clones
the newest import as its own disk, with its cloud-init and SSH key from Secrets:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: fedora
  namespace: vms
spec:
  components:
    - name: fedora
      type: kubevirt/v1alpha1/golden-image
      properties:
        registry: docker://quay.io/containerdisks/fedora:latest
        size: 10Gi
    - name: build-box
      type: kubevirt/v1alpha1/vm
      dependsOn: [fedora]
      properties:
        size:
          instancetype:
            name: u1.medium
        preference:
          name: fedora
        boot:
          dataSource:
            name: fedora
            size: 30Gi
        cloudInit:
          userDataSecret: build-box-init
        sshKeys:
          - secret: build-box-ssh
```

```shell
kubectl -n vms create secret generic build-box-init --from-file=userdata=cloud-init.yaml
kubectl -n vms create secret generic build-box-ssh --from-file=key=$HOME/.ssh/id_ed25519.pub
```

A VM cloning a golden image from another namespace, such as a shared `images`, needs CDI's leave to read it: KubeVirt
asks as the VM namespace's `default` ServiceAccount, and until it's granted the VM stays stopped with "not authorized
to create DataVolume" in its status. Grant it once per namespace of VMs:

```yaml
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: clone-golden-images
  namespace: images
rules:
  - apiGroups: ["cdi.kubevirt.io"]
    resources: ["datavolumes/source"]
    verbs: ["create"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: clone-golden-images-vms
  namespace: images
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: Role
  name: clone-golden-images
subjects:
  - kind: ServiceAccount
    name: default
    namespace: vms
```

Secrets stay in Secrets. Everything in an Application is kept in plain text, in the Application and in KubeVela's
ResourceTracker, so the `vm` component refuses inline cloud-init that sets a password, and takes keys, cloud-init and
registry credentials by the name of a Secret.

### Storage

A VM booting from a container disk needs no storage. Every other boot disk is a PersistentVolumeClaim, so the cluster
needs a StorageClass. CDI reads the class's access and volume modes from its StorageProfile, which it fills in for the
provisioners it knows. For one it doesn't, such as k3d's and kind's `local-path`, a disk stays pending with "no
accessMode specified in StorageProfile": give each disk `accessModes`, or set them once on the StorageProfile:

```shell
kubectl patch storageprofile local-path --type=merge \
  -p '{"spec":{"claimPropertySets":[{"accessModes":["ReadWriteOnce"],"volumeMode":"Filesystem"}]}}'
```

CDI honours `WaitForFirstConsumer`: on a class that binds where a pod lands, such as k3d's `local-path`, an import
waits for the VM that uses it, and a `data-volume` reads healthy, waiting for its VM. Live migration needs disks every
node can reach: `ReadWriteMany`, or block storage that allows it.

### Starting and stopping VMs

KubeVela keeps each VM as its component renders it, `runStrategy` included. A VM stopped with `virtctl stop` starts
again at KubeVela's next check, within minutes. Start and stop VMs by changing `runStrategy` in the Application:
`Halted` stops a VM and keeps it stopped, `Always` runs it.

Where people start and stop VMs with `virtctl`, leave `runStrategy` to them with an `apply-once` rule in the
Application. KubeVela then sets it when it creates the VM, and never again:

```yaml
policies:
  - name: virtctl-runs-vms
    type: apply-once
    properties:
      enable: true
      rules:
        - selector:
            resourceTypes: ["VirtualMachine"]
          strategy:
            path: ["spec.runStrategy"]
```

### virtctl

`virtctl` opens a VM's console, VNC and SSH, uploads disk images, and starts, stops and migrates VMs. The addon doesn't
install it; take the one for your KubeVirt version from its release, or through krew:

```shell
curl -fsSLo virtctl https://github.com/kubevirt/kubevirt/releases/download/v1.10.0/virtctl-v1.10.0-darwin-arm64
chmod +x virtctl
kubectl krew install virt   # or, as kubectl virt
```

```shell
virtctl console cirros -n vms                       # the serial console; Ctrl+] leaves it
virtctl ssh cirros -n vms -i ~/.ssh/id_ed25519 -l cirros
virtctl image-upload dv my-disk -n vms --image-path=disk.qcow2 --size=10Gi
```

## Upgrading

`vela addon upgrade kubevirt` with a newer `version` upgrades the operators, and they upgrade KubeVirt and CDI. KubeVirt
upgrades one minor at a time and never goes back, so the addon refuses a skipped minor and a downgrade.

```shell
vela addon upgrade kubevirt version=1.10.0
```

Running VMs keep their old `virt-launcher` until they move: `workloadUpdate` is `live-migrate` by default, which
migrates those that can (shared disks, and a second node to go to) and leaves the rest on the old version until they
restart. `live-migrate-or-evict` restarts those that can't migrate; `none` leaves them all until they restart.

## Disabling

Disabling the addon deletes the `KubeVirt` and `CDI` resources first, while their operators still run to remove what
they made, then the operators. `vela addon disable` refuses while an Application uses the addon's definitions. Past
that, KubeVirt refuses to go while VMs exist, so a disable never takes a VM: the addon sits deleting, with "Rejecting
the uninstall request, since there are still Virtual Machines present" in its status, until you remove them.

CDI holds back for DataVolumes you made, but not for a golden image's imports: those go with CDI. Copy one you want to
keep into a `data-volume` of its own first.

The operators remove the CRDs they made. The `kubevirts` and `cdis` CRDs, which the addon's Jobs applied, stay behind,
empty; delete them on each cluster if you're done with KubeVirt:

```shell
kubectl delete crd kubevirts.kubevirt.io cdis.cdi.kubevirt.io
```

`removeWorkloadsOnDisable=true` deletes every VM, VM instance and DataVolume, with their disks, instead. Set it and
apply before disabling, only when you mean it.

## Already running KubeVirt?

The addon refuses to install where an operator it didn't install already runs KubeVirt or CDI: OpenShift
Virtualization, Harvester, SUSE Edge, or one from `kubectl apply`. Keep that install, and have the addon install only
its definitions:

```shell
vela addon enable kubevirt installOperators=false
```

`data-volume`, `golden-image` and the VM's `dataSource` and `import` boot disks need CDI there too.
