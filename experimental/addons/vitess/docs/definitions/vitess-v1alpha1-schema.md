The step changes a keyspace's schema: `sql` holds DDL statements, separated by semicolons, and `vschema` the
keyspace's VSchema, which says how its tables shard. It runs `vtctldclient` in a Job beside the cluster, from the
cluster's own vtctld image, against its vtctld, and waits until every change is done.

By default each statement runs as an online schema change (`strategy: vitess`): Vitess copies the table in the
background and swaps it in, with no lock on the table, and the step waits for each migration to complete, failing
with Vitess's message if one fails. `strategy: direct` runs each statement on every shard's primary at once, as MySQL
does, locking the table while it runs.

The Job is labelled `vitess.oam.dev/step: <cluster>`, which the cluster's NetworkPolicies let reach vtctld. It runs as
a non-root user with no service account token, and needs no Kubernetes access: vtctld takes no credentials, so the
NetworkPolicies are what keep anything else out. `timeout` bounds the Job, 30 minutes by default; a large table's online change can
need more.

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
  workflow:
    steps:
      - name: deploy
        type: deploy
      - name: schema
        type: vitess/v1alpha1/schema
        properties:
          cluster: orders
          keyspace: commerce
          sql: |
            CREATE TABLE IF NOT EXISTS product (sku VARBINARY(128), description VARBINARY(128), price BIGINT, PRIMARY KEY (sku));
            CREATE TABLE IF NOT EXISTS customer (customer_id BIGINT NOT NULL AUTO_INCREMENT, email VARBINARY(128), PRIMARY KEY (customer_id));
          vschema:
            tables:
              product: {}
              customer: {}
