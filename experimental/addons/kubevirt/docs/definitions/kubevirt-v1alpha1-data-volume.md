The component makes a CDI DataVolume: a PersistentVolumeClaim that CDI fills, from a disk image in a registry, a file
at a URL, a copy of another claim, an upload with `virtctl image-upload`, or nothing at all. A VM uses it through
`boot.pvc` or by mounting it; KubeVirt's own `dataVolume` volumes name it too.

A VM that boots from a disk of its own makes that disk itself (`boot.dataSource` or `boot.import` on
`kubevirt/v1alpha1/vm`), so this component is for volumes that live apart from any one VM: a disk to attach to
several in turn, a base image to clone, or an upload target.

Credentials for a registry or a server are a Secret in the same namespace, with the keys `accessKeyId` and
`secretKey`, named in `secretRef`; a private CA is a ConfigMap, named in `certConfigMap`.

The component is healthy once the volume is filled, ready for an upload, or waiting for its first VM. A StorageClass
with `volumeBindingMode: WaitForFirstConsumer`, such as k3d's `local-path`, binds a claim only where its first pod runs,
so CDI waits for a VM before it imports anything; the message says so. While an import runs, the message gives CDI's
progress.

## Example

A Fedora disk imported from a registry, for VMs to boot from by its claim:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: disks
  namespace: vms
spec:
  components:
    - name: fedora-root
      type: kubevirt/v1alpha1/data-volume
      properties:
        source:
          registry:
            url: docker://quay.io/containerdisks/fedora:42
        size: 10Gi
```
