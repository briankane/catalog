The component makes a database inside a Postgres cluster that another component, or another Application, runs,
with a role of its own to own it. CloudNativePG generates the role's password into a Secret named for the component
with `-owner-password` after it, with `username`, `password` and `pgpass` keys; `owner.rotate` has the operator
write a new one on a schedule. So each app gets a database and credentials of its own, from one shared cluster, with
no password written anywhere.

The database is named for the component, with hyphens as underscores, unless `name` says otherwise; the role takes
the database's name unless `owner.name` does. `postgres`, `template0` and `template1` are refused: they belong to the
cluster.

The cluster must be in the Application's namespace: CloudNativePG reads it there. When the component goes, the
database and role stay in the cluster, with their data, unless `reclaim` is `delete`.

Its status is healthy once the operator has made both the database and the role; until then it says which is
waiting and why, such as the cluster not being ready yet. Its details give the Secret and the host.

## Example

A database for the `orders` app in the `shop-db` cluster, its owner's password rotated every 30 days, and the app
reading it:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders
  namespace: default
spec:
  components:
    - name: orders
      type: cloudnative-pg/v1alpha1/database
      properties:
        cluster: shop-db
        owner:
          rotate: 720h
        extensions:
          - name: pg_trgm
    - name: orders-api
      type: webservice
      dependsOn: [orders]
      properties:
        image: ghcr.io/example/orders-api:1.0.0
        env:
          - name: PGHOST
            value: shop-db-rw
          - name: PGDATABASE
            value: orders
          - name: PGUSER
            valueFrom:
              secretKeyRef:
                name: orders-owner-password
                key: username
          - name: PGPASSWORD
            valueFrom:
              secretKeyRef:
                name: orders-owner-password
                key: password
```
