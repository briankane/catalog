The component makes a Longhorn backup target in `longhorn-system`, besides the default one the addon's `backupTarget`
sets: an S3 bucket, an NFS export, an SMB share or an Azure container. A StorageClass sends its backups there by naming
it in `backupTarget`.

Its credentials are a Secret you make in `longhorn-system`, named in `credentialSecret`: for S3, the keys
`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` and, for a store other than AWS, `AWS_ENDPOINTS`. The component names it
and never reads it. `pollInterval` is how often Longhorn looks at the target for backups made elsewhere, such as from
another cluster.

It's refused outside `vela-system`, and under the name `default`, which is the addon's own.

The component is healthy once Longhorn reaches the target; until then its message gives what Longhorn says is wrong.

## Example

A second S3 bucket, in another region, its keys in `longhorn-offsite-credentials`:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: longhorn-offsite
  namespace: vela-system
spec:
  components:
    - name: offsite
      type: longhorn/v1alpha1/backup-target
      properties:
        url: s3://longhorn-offsite@eu-west-1/backups
        credentialSecret: longhorn-offsite-credentials
        pollInterval: 30m
```
