The component is an NVIDIADriver: the driver version and kernel modules the operator installs on the nodes its
`nodeSelector` picks. It needs the addon's `driver` set to `pools`; otherwise the operator runs one driver for every
GPU node itself, ignores every NVIDIADriver, and the component says so.

With `driver=pools` the addon keeps a default NVIDIADriver of its own, named `default`, for every GPU node no other
driver selects, at the addon's `driverVersion`. Add a component per pool that needs something else. Each GPU node
takes one driver, so pools must not overlap: the operator refuses a node two drivers select, and says so in their
status. Write a driver with `default: true` (and no `nodeSelector`) to replace the addon's own fallback.

`kernelModuleType: open` is what Hopper and Blackwell GPUs need from driver 560. A change of `version` rolls across
the pool's nodes as `upgradePolicy` says, one node at a time by default, evicting its GPU pods first.

The status is the operator's: ready once every selected node runs the driver, or installing, with the reason, until
then. Building a driver takes a few minutes per node, longer the first time.

## Example

Open kernel modules on the H100 pool, and an older driver for the A10 pool:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: gpu-drivers
  namespace: default
spec:
  components:
    - name: h100-open
      type: nvidia-gpu/v1alpha1/driver
      properties:
        version: 580.95.05
        kernelModuleType: open
        nodeSelector:
          nvidia.com/gpu.product: NVIDIA-H100-80GB-HBM3
    - name: a10-570
      type: nvidia-gpu/v1alpha1/driver
      properties:
        version: 570.195.03
        nodeSelector:
          nvidia.com/gpu.product: NVIDIA-A10
```
