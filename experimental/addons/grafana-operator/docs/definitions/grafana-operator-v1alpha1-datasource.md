The component makes a GrafanaDatasource: a data source grafana-operator keeps in Grafana. `type` is the data source
plugin, such as `prometheus`, `loki`, `tempo` or `grafana-postgresql-datasource`, and `jsonData` its settings as
Grafana's API takes them.

A password, token or header value is never written into the app. Each entry in `secrets` fills one field of the
plugin's `secureJsonData` from a Secret key in the app's namespace, read by grafana-operator as it sends the data
source to Grafana; `prefix` goes in front of the value, such as `Bearer ` for an Authorization header.
`basicAuthUser` turns on basic auth, with its password in `secrets` as `basicAuthPassword`.

Its status says how many Grafanas took it, and turns unhealthy with the operator's message when the Secret is
missing, when Grafana refuses it, or when no Grafana matches its `instanceSelector`.

## Examples

A PostgreSQL database, its password read from the Secret `orders-db-grafana`:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders-db-datasource
  namespace: default
spec:
  components:
    - name: orders-db
      type: grafana-operator/v1alpha1/datasource
      properties:
        name: Orders DB
        type: grafana-postgresql-datasource
        url: orders-db.default.svc:5432
        user: grafana
        database: orders
        jsonData:
          sslmode: disable
        secrets:
          - field: password
            secretRef:
              name: orders-db-grafana
              key: password
```

A Loki behind a gateway that wants a bearer token:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: logs-datasource
  namespace: default
spec:
  components:
    - name: logs
      type: grafana-operator/v1alpha1/datasource
      properties:
        name: Logs
        type: loki
        url: https://logs.example.com
        jsonData:
          httpHeaderName1: Authorization
        secrets:
          - field: httpHeaderValue1
            prefix: 'Bearer '
            secretRef:
              name: logs-token
              key: token
```
