## Security

Longhorn holds every byte its volumes hold, and runs privileged on every node to do it. What the addon decides for you,
and what's left to decide:

### What runs privileged

The managers, instance managers and CSI node plugins run privileged, with the host's `/dev`, `/proc` and the kubelet's
directory, on every node Longhorn runs on. That's what block storage on the nodes needs, so `longhorn-system` is
labelled for the `privileged` Pod Security level, and nothing else is. `nodeSelector` keeps all of it to the nodes you
name.

### Secrets

The addon never renders a credential. Where Longhorn needs one, a parameter names a Secret you make in
`longhorn-system`, and only Longhorn reads it:

| Parameter or field | The Secret holds |
| --- | --- |
| `backupTarget.credentialSecret`, `backup-target`'s `credentialSecret` | the backup store's keys |
| `ui.ingress.auth.basicAuthSecret` | the UI's htpasswd lines |
| `ui.ingress.tlsSecret` | the UI's certificate |
| `imagePullSecret` | the registry's credentials |
| `storage-class`'s `encryption.secret` | the volumes' encryption key |

So no Secret's data goes into the addon's Application, its revisions or the ResourceTrackers KubeVela keeps of what it
applied.

Longhorn 1.13 lets its CSI controller read every Secret in the cluster by default, for StorageClasses that name
provisioner-side Secrets. The addon turns that off (`csiControllerSecretAccess=false`), and the `storage-class`
component's encryption names its key on the node side alone: the node reads it when it mounts, stages or grows a
volume, and the controller needs none. Longhorn 1.12 has no such switch, and its CSI controller keeps the access.

### The UI

The UI has no sign-in, and can delete every volume, backup and node. It's reached only by `kubectl port-forward` unless
`ui.ingress` is set, and that's refused without one sign-in in front of it. Give it `tlsSecret` too: without it the
basic-auth password crosses the network in the clear.

### Who makes classes, jobs and targets

`storage-class`, `recurring-job` and `backup-target` are refused outside `vela-system`. A StorageClass is cluster-wide,
a recurring job takes every volume that names it or its group, and a backup target receives the backups of any class
or job that names it, so each is the platform team's.

### Uninstalling

Uninstalling Longhorn deletes every volume. The addon won't, while any Longhorn volume exists, or before
`allowUninstall=true`: admission policies refuse the disable, and a check refuses `allowUninstall=true` itself while
volumes remain.
