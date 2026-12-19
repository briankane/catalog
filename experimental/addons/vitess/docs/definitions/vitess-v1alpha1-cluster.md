The component runs one Vitess cluster: a `VitessCluster` that vitess-operator turns into vtgate, vtctld, a tablet
(vttablet beside mysqld, on a volume of its own) for each replica of each shard of each keyspace, vtorc for failover,
and three etcd pods for the cluster's topology. Applications connect to vtgate with any MySQL client.

Beside the `VitessCluster` it renders:

- a Service named for the component, on port 3306, in front of vtgate, since the Services the operator makes carry a
  hash in their names;
- the init script each tablet runs on an empty data directory, as a Secret `<name>-init-db`: upstream's script for the
  major, which creates Vitess's own users and sets no password;
- two NetworkPolicies (`isolation`), as vtctld, the tablets, mysqld, vtorc and etcd take no credentials: only the
  cluster's own pods, the crate's steps and the operator may reach them, and only vtgate's MySQL port is open to the
  namespace, and to the `clients` named;
- a cert-manager `Certificate` for vtgate, with `tls.issuer`;
- an account the operator's backup controller runs as for this cluster, with `backup`;
- a PodMonitor for every Vitess pod, with `monitoring`.

`version` is required, with no default, so an addon upgrade never moves a cluster to another Vitess major: change it
here, one major at a time. `users` names the Secret holding vtgate's `users.json`, and is required too: a cluster with
no users lets anyone in, which `allowPasswordless` allows only on purpose, for a test cluster, and the component's
status then warns about it.

The cluster is protected from deletion: the addon's admission policy refuses deleting a `VitessCluster` labelled
`vitess.oam.dev/deletion-protection=true`, which the component sets while `deletionProtection` is on, as deleting it
deletes every tablet's volume. To delete one, set `deletionProtection: false`, apply that on its own, then delete
it; if the Application is already being deleted, label the `VitessCluster` `vitess.oam.dev/deletion-protection=false`
instead. The same policies refuse changing a keyspace's shard count in place, which would drop its data, and moving
Vitess more than one major at a time or back.

The component is healthy once the operator has taken up its latest spec, vtgate is available in every cell and every
keyspace has all its shards and tablets ready and, under the `Immediate` update strategy, on its latest spec, so
a step after `deploy` never runs while tablets restart. Its message names the first thing that isn't, and its details give the
`host`, `port`, `usersSecret`, `keyspaces` and the `vtctld` Service.

## Example

A cluster with one unsharded keyspace and one in two shards, its users in the Secret `orders-users`:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders
  namespace: vitess
spec:
  components:
    - name: orders
      type: vitess/v1alpha1/cluster
      properties:
        version: "24"
        users:
          secret: orders-users
        keyspaces:
          - name: commerce
          - name: customer
            shards: 2
            storage:
              size: 20Gi
