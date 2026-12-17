The component keeps a golden image current: a CDI DataImportCron that imports a registry image on a schedule, when
its digest has changed, and points a DataSource of the component's name at the newest import. A VM clones it with
`boot.dataSource` on `kubevirt/v1alpha1/vm`, as its own disk, so a VM made today starts from today's image and VMs
already running keep theirs.

The newest `keep` imports are kept, 3 by default, and older ones deleted. Removing the component stops the imports;
CDI leaves the newest one and the DataSource pointing at it, so VMs can still be made from it, until you delete them.
The VMs cloned from it keep their own disks either way.

The component is healthy once the newest import is up to date. Its message names the import, and the details carry
its time and digest. The first import starts at once, not at the first scheduled time.

## Example

Fedora, checked for a new digest every night at three, in a namespace of images shared by every team's VMs:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: images
  namespace: images
spec:
  components:
    - name: fedora
      type: kubevirt/v1alpha1/golden-image
      properties:
        registry: docker://quay.io/containerdisks/fedora:latest
        size: 10Gi
```
