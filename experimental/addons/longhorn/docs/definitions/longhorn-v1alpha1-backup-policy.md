The trait puts a component's claims under Longhorn recurring jobs, by labelling them: Longhorn reads the labels, and
runs the jobs and groups named for the claim's volume, beside any its StorageClass names. It labels the claims a
StatefulSet makes from its `volumeClaimTemplates` without being told their names, and claims the `storage` or
`longhorn/v1alpha1/volume` trait makes when `claims` names them; list it after that trait.

A component whose workload has no claim templates, and names no `claims`, is refused: there would be nothing to label.

Its message names the jobs it labels for. Whether a backup worked shows on the Longhorn volume, not here.

## Example

A StatefulSet's database volumes, backed up nightly and in the `critical` group:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders
  namespace: shop
spec:
  components:
    - name: orders-db
      type: k8s-objects
      properties:
        objects:
          - apiVersion: apps/v1
            kind: StatefulSet
            metadata:
              name: orders-db
            spec:
              serviceName: orders-db
              selector:
                matchLabels:
                  app: orders-db
              template:
                metadata:
                  labels:
                    app: orders-db
                spec:
                  containers:
                    - name: postgres
                      image: postgres:17
              volumeClaimTemplates:
                - metadata:
                    name: data
                  spec:
                    accessModes: [ReadWriteOnce]
                    storageClassName: longhorn
                    resources:
                      requests:
                        storage: 20Gi
      traits:
        - type: longhorn/v1alpha1/backup-policy
          properties:
            recurringJobs:
              - name: nightly-backup
              - name: critical
                group: true
```
