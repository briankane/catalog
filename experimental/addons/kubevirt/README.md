# KubeVirt (experimental)

Installs [KubeVirt](https://kubevirt.io/), which runs virtual machines on Kubernetes beside your containers, with the
Containerized Data Importer (CDI) to import and keep their disks. Both operators go on the hub, or on the clusters
`clusters` names, and a check after the install says whether a VM can run there.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kubevirt                              # KubeVirt 1.10.0 and CDI 1.67.0 on the hub
vela addon enable kubevirt emulation=true replicas=1    # a test cluster with no /dev/kvm, such as k3d
vela addon enable kubevirt installOperators=false       # the definitions alone, for a KubeVirt already running
```

VMs run at full speed only on nodes with `/dev/kvm`; `emulation=true` runs them, slowly, where there's none.

| Definition | Type | What it is |
| --- | --- | --- |
| `kubevirt/v1alpha1/vm` | Component | A VirtualMachine, sized by an instancetype or CPU and memory, booting from a container image, a golden image, an import or a claim |
| `kubevirt/v1alpha1/data-volume` | Component | A DataVolume: a claim CDI fills from a registry, a URL, another claim or an upload |
| `kubevirt/v1alpha1/golden-image` | Component | A DataImportCron keeping an image current, as a DataSource for VMs to clone |
| `kubevirt/v1alpha1/expose` | Trait | A Service in front of a VM: SSH, RDP or the guest's own ports |

Needs KubeVela 1.12 or later and Kubernetes 1.34 or later (1.33 for the definitions alone). `version` is 1.10.0 or
1.9.1, upgraded one minor at a time. Disabling waits until every VM and DataVolume is gone, unless
`removeWorkloadsOnDisable` is on.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/kubevirt/guide.
