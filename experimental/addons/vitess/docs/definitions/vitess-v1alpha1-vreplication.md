The step runs one phase of a Vitess VReplication workflow: `move-tables`, which moves tables from one keyspace to
another, or `reshard`, which splits or merges a keyspace's shards. Each phase is a step of its own, so a workflow can
stop for an approval between them, or wait a day with the copy running:

| `action` | What it does |
| --- | --- |
| `create` | Starts the copy, then waits until every stream has copied its tables and is replicating, catching up |
| `switch-traffic` | Sends reads and writes to the target, refusing while replication lags more than `maxLag` |
| `reverse-traffic` | Sends them back to the source, which the workflow has kept in step |
| `complete` | Removes the source's copy, once traffic has switched |
| `cancel` | Drops the workflow, before traffic has switched |

A reshard needs the new shards running first: set `reshardTo` on the keyspace, so the operator brings them up beside
the old ones, then run `create` with `sourceShards` and `targetShards`, `switch-traffic` and `complete`, then set
`shards` to the new count and take `reshardTo` out. The addon's policy refuses changing `shards` in place, which would
drop the data.

The step runs `vtctldclient` in a Job beside the cluster, as the `vitess/v1alpha1/schema` step does. `timeout` bounds
it, 2 hours by default; `create` on a large keyspace can need more.

## Example

Moving the `customer` tables out of `commerce` into a keyspace of their own, with an approval before the switch:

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
  workflow:
    steps:
      - name: deploy
        type: deploy
      - name: copy
        type: vitess/v1alpha1/vreplication
        properties:
          cluster: orders
          type: move-tables
          workflow: commerce2customer
          keyspace: customer
          action: create
          source: commerce
          tables: [customer, corder]
      - name: approve
        type: suspend
      - name: switch
        type: vitess/v1alpha1/vreplication
        properties:
          cluster: orders
          type: move-tables
          workflow: commerce2customer
          keyspace: customer
          action: switch-traffic
      - name: complete
        type: vitess/v1alpha1/vreplication
        properties:
          cluster: orders
          type: move-tables
          workflow: commerce2customer
          keyspace: customer
          action: complete
