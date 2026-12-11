The component makes a GrafanaDashboard: a dashboard grafana-operator keeps in Grafana, from one `source`. That's a
dashboard published on grafana.com, by id; a URL serving its JSON; the JSON itself, as Grafana exports it; or a key of
a ConfigMap in the app's namespace. `folder` names the Grafana folder to put it in, made if it's missing, or
`folderRef` names a [`folder`](/addons/catalog/grafana-operator/definitions/grafana-operator-v1alpha1-folder)
component of the same app.

A dashboard keeps the uid in its JSON, so two components with the same dashboard, such as one grafana.com id in two
apps, are one dashboard in Grafana, each moving it to its own folder in turn. Give one its own `uid` to keep both.

A dashboard exported for sharing asks for its data sources as inputs, listed in its `__inputs`, such as
`DS_PROMETHEUS`. `datasources` answers each by the name of a data source in Grafana.

The operator puts the dashboard back as written every `resyncPeriod`, so an edit made in Grafana's UI lasts until
then. Its status says how many Grafanas took it, and turns unhealthy with Grafana's own message when one refuses it,
or when no Grafana matches its `instanceSelector`.

## Examples

Node Exporter Full from grafana.com, with the prometheus addon's Prometheus as its data source, and the app's own
dashboard from its JSON, both in a folder of the app's:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-dashboards
  namespace: default
spec:
  components:
    - name: shop
      type: grafana-operator/v1alpha1/folder
      properties:
        title: Shop
    - name: node-exporter
      type: grafana-operator/v1alpha1/dashboard
      properties:
        source:
          grafanaCom:
            id: 1860
            revision: 37
        folderRef: shop
        datasources:
          - inputName: DS_PROMETHEUS
            datasourceName: Prometheus
    - name: orders
      type: grafana-operator/v1alpha1/dashboard
      properties:
        source:
          json: |
            {
              "title": "Orders",
              "panels": [
                {
                  "type": "timeseries",
                  "title": "Requests",
                  "gridPos": {"x": 0, "y": 0, "w": 24, "h": 8},
                  "targets": [{"expr": "sum(rate(http_requests_total{job=\"orders\"}[5m]))"}]
                }
              ]
            }
        folderRef: shop
```
