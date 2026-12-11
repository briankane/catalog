The trait backs up the cluster component it's on, on a schedule, through the Barman Cloud Plugin, to the object store
the cluster's `backup` names. It needs the addon's `backups` on, and the cluster's `backup` set: the trait can't see
the component's properties, so without it each backup fails, and the trait's status says so.

`schedule` takes the usual five cron fields, in UTC, or a descriptor such as `@daily`; CloudNativePG's own schedule
has a seconds field first, which the trait adds. A backup is taken from a replica where there is one, unless `target`
is `primary`. The backups are kept for the object store's `retention`, and stay in the store when the trait or the
cluster goes.

Its status gives when the last backup started and when the next is due.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: billing-db
  namespace: default
spec:
  components:
    - name: billing-db
      type: cloudnative-pg/v1alpha1/cluster
      properties:
        backup:
          objectStore: backups
      traits:
        - type: cloudnative-pg/v1alpha1/scheduled-backup
          properties:
            schedule: 30 1 * * *
            immediate: true
```
