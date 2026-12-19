The trait adds a keyspace to a `vitess/v1alpha1/cluster` component, so the team that owns a keyspace can keep its
settings in a trait of its own, beside a cluster another team runs. It takes the same settings as an entry in the
component's `keyspaces`, and the cluster's cells, pod placement, lockserver settings, monitoring and MySQL 8.4
preparation, so its tablets run as the component's own do.

A keyspace is set in one place: the trait refuses one the component's `keyspaces` already lists, rather than merge two
sets of settings for it. The cluster component's status reports the keyspace's shards and tablets with the rest.

## Example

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
      traits:
        - type: vitess/v1alpha1/keyspace
          properties:
            name: customer
            shards: 2
