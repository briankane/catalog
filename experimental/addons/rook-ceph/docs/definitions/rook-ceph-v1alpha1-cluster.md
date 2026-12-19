The component makes a CephCluster in `rook-ceph`: Ceph's monitors, which keep the cluster map, its managers, and an
OSD on each disk `storage` gives it. Pools, filesystems and object stores are components of their own, on top of it.
See the [addon's page](/addons/catalog/rook-ceph/) for choosing disks and for a test cluster on one node.

It refuses settings that lose data quietly: one monitor without `allowSingleMon`, every empty disk without
`storage.allDevices.confirm`, and `wipeOnDelete` without a `wipeConfirmation` naming the cluster. `cephImage` must be a
Ceph that Rook 1.21 runs: Squid 19.2 or later, Tentacle 20.2.1 or later, or Umbrella 21.2 or later.

The component is healthy once Rook reports the cluster Ready and Ceph reports `HEALTH_OK` or `HEALTH_WARN`. The
message gives Ceph's first health check, worst first, or a summary: Ceph's version, its monitors and OSDs, and the space
used. While it's being deleted, it says what Rook is waiting for.

## Example

Three nodes with a disk each, named so that they survive a reboot:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: ceph
  namespace: vela-system
spec:
  components:
    - name: ceph
      type: rook-ceph/v1alpha1/cluster
      properties:
        storage:
          nodes:
            - name: storage-1
              devices:
                - name: /dev/disk/by-id/nvme-eui.0025385b71b2d1a1
            - name: storage-2
              devices:
                - name: /dev/disk/by-id/nvme-eui.0025385b71b2d1a2
            - name: storage-3
              devices:
                - name: /dev/disk/by-id/nvme-eui.0025385b71b2d1a3
                  deviceClass: ssd
        resources:
          osd:
            requests:
              cpu: "1"
              memory: 4Gi
            limits:
              memory: 8Gi
```
