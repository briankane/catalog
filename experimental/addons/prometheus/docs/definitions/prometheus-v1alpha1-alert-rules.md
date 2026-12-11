The component makes a PrometheusRule with one group, named for the component. Each alert fires to Alertmanager while
its query returns anything for longer than `for`, labelled with its `severity`, and carries `summary`, `description`
and `runbook` as annotations for the receivers to show. Each recording rule keeps a query's result as a new series,
named by convention `level:metric:operations`, so dashboards and alerts read it cheaply.

Prometheus checks each query when it loads the rule: the component's status names each Prometheus that loaded it,
and one that refused a query turns it unhealthy with Prometheus's own message. Where the alerts go is
[`alertmanager-config`](/addons/catalog/prometheus/definitions/prometheus-v1alpha1-alertmanager-config)'s to say.

## Example

An alert when the shop's orders service starts returning errors, and a recording rule for its request rate:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-alerts
  namespace: default
spec:
  components:
    - name: orders-alerts
      type: prometheus/v1alpha1/alert-rules
      properties:
        alerts:
          - name: OrdersFailing
            expr: sum(rate(http_requests_total{job="orders",code=~"5.."}[5m])) > 0
            for: 5m
            severity: critical
            summary: orders is returning errors
            description: '{{ $value }} errors a second over the last 5 minutes'
        records:
          - name: job:http_requests:rate5m
            expr: sum by (job) (rate(http_requests_total[5m]))
```
