The trait puts PgBouncer in front of the cluster component it's on, so many short-lived connections share a few to
Postgres. It makes a CloudNativePG `Pooler`, reached at its own Service, named for the cluster with `-pooler-rw`
after it (or `-pooler-ro`, with `type: ro`, for the replicas). Apps connect to it as they would to the cluster, with
the same users and Secrets.

PgBouncer comes from the addon's image catalog, so it moves with the addon. `poolMode: transaction` shares far more,
but breaks what lives in a session, such as `SET` and, with some drivers, prepared statements.

Its status gives the pool mode, the instances and the host once the pooler is active, and the operator's reason when
it isn't. It reads healthy once PgBouncer is running; whether Postgres is ready behind it is on the cluster
component's status.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-db
  namespace: default
spec:
  components:
    - name: shop-db
      type: cloudnative-pg/v1alpha1/cluster
      properties:
        instances: 2
      traits:
        - type: cloudnative-pg/v1alpha1/pooler
          properties:
            instances: 2
            poolMode: transaction
            parameters:
              max_client_conn: "500"
```
