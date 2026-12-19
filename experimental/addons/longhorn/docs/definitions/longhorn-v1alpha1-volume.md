The trait gives a component's pods Longhorn volumes. Each entry in `volumes` is a PersistentVolumeClaim of its own on a
Longhorn StorageClass, mounted into the first container at `mountPath`, or given as a raw device with `volumeMode:
Block`. It applies to Deployments, StatefulSets and Jobs.

- `accessMode: ReadWriteOnce`, the default, attaches the volume to one node at a time, so it's refused on a workload
  with more than one replica. `ReadWriteMany` shares it over NFS, through a share manager pod Longhorn starts for the
  volume; every node then needs an NFSv4.1 client (`nfs-common`).
- `restoreFrom.snapshot` makes the claim from a VolumeSnapshot in the namespace, and `restoreFrom.claim` copies another
  claim there. Either is read only when the claim is first made.
- `recurringJobs` puts the claim under recurring jobs or groups, beside its class's.
- A larger `size` later grows the claim, where its class allows expansion. Kubernetes refuses a smaller one.

The trait is healthy once each of its claims is bound, so the component waits on its storage; whether the pods started
shows in the component's own health.

## How it differs from the storage trait

KubeVela's own `storage` trait makes claims too, of any StorageClass, alongside ConfigMaps, Secrets and emptyDirs. This
one is for Longhorn alone, and adds what Longhorn does with a claim:

| | `storage` | `longhorn/v1alpha1/volume` |
| --- | --- | --- |
| Storage classes | any | Longhorn's |
| Restores from a VolumeSnapshot or another claim | through its `dataSource` field, as Kubernetes writes it | `restoreFrom.snapshot` or `restoreFrom.claim` |
| Recurring jobs | no | `recurringJobs`, as labels Longhorn reads |
| ReadWriteOnce on more than one replica | applied, and the pods past the first never start | refused |
| Health | the component's | waits for each claim to be bound |
| Mounts | every container, or those named | the first container |

Use `storage` for a ConfigMap, a Secret or an emptyDir, and either for a claim; don't put the same claim name in both.

## Example

A shared upload directory for three replicas, made from last night's snapshot and backed up by the `critical` group:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: web
      type: webservice
      properties:
        image: ghcr.io/example/shop:2.4.0
        cpu: "0.5"
      traits:
        - type: scaler
          properties:
            replicas: 3
        - type: longhorn/v1alpha1/volume
          properties:
            volumes:
              - name: uploads
                mountPath: /srv/uploads
                storageClass: longhorn
                size: 50Gi
                accessMode: ReadWriteMany
                restoreFrom:
                  snapshot: uploads-20261218
                recurringJobs:
                  - name: critical
                    group: true
```
