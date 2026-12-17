The component makes a KubeVirt VirtualMachine: a VM that runs in a pod, beside your containers, on a node with
`/dev/kvm`. It's sized by an instancetype, such as `u1.small` from the common instancetypes the addon installs, or by
CPU and memory of its own, and boots from one of four places:

| `boot` | What the VM gets | Needs CDI |
| --- | --- | --- |
| `containerDisk` | A disk image in a container image, read fresh at every start: nothing written survives a restart | No |
| `dataSource` | A disk of its own, cloned from a golden image such as a `kubevirt/v1alpha1/golden-image` keeps current | Yes |
| `import` | A disk of its own, imported once from a registry (`docker://`) or a URL (`https://`) | Yes |
| `pvc` | An existing PersistentVolumeClaim, used as it is | No |

The disks the VM makes for itself are DataVolumes named after it, `<vm>-rootdisk` and `<vm>-<disk>` for each of
`disks`. Removing the component deletes the VM and those disks; a `pvc` is left alone.

cloud-init configures the guest on its first boot. Anything secret goes in a Secret in the VM's namespace, under the key
`userdata`, named in `cloudInit.userDataSecret`: the component refuses inline `userData` that sets a password
(`password`, `passwd`, `chpasswd`, `hashed_passwd` or `plain_text_passwd`), since everything in an Application is kept
in plain text, in the Application and in KubeVela's ResourceTracker. SSH keys come from Secrets too, through `sshKeys`:
each key of each Secret is one public key, and cloud-init adds them to the guest's default user.

`runStrategy` decides whether KubeVela keeps the VM running: `Always` by default. KubeVela puts the VM's spec back as
the component renders it, so a VM stopped with `virtctl stop` starts again within minutes. Stop it by setting
`runStrategy: Halted`; the addon's [guide](/addons/catalog/kubevirt/guide#starting-and-stopping-vms) has an
`apply-once` rule for teams that start and stop VMs with `virtctl`.

The component is healthy once the VM is running and Ready, or, with `runStrategy: Halted`, once it has stopped. Its
message is KubeVirt's status, with the reason while it isn't Ready, and says when no node offers KVM, and when a change
needs a restart to take effect.

## Example

A cirros VM from a container disk, sized `u1.nano`, with SSH on a node port:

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

## Examples

A Fedora VM with a disk of its own, cloned from a golden image, a data disk, and its cloud-init and SSH key from
Secrets:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: build-box
  namespace: vms
spec:
  components:
    - name: build-box
      type: kubevirt/v1alpha1/vm
      properties:
        size:
          instancetype:
            name: u1.medium
        preference:
          name: fedora
        boot:
          dataSource:
            name: fedora
            namespace: images
            size: 30Gi
        disks:
          - name: data
            size: 50Gi
        cloudInit:
          userDataSecret: build-box-init
        sshKeys:
          - secret: build-box-ssh
```
