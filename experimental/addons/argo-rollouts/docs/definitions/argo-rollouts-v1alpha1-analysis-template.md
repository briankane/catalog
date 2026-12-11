The component writes an AnalysisTemplate named for it: the metrics to measure, and the condition each must meet. A
`rollout` trait's analysis steps, its background analysis and the `analysis` step run it by name. `clusterScoped`
makes a ClusterAnalysisTemplate instead, which a Rollout in any namespace can use.

A metric reads Prometheus (the prometheus addon's, at `http://prometheus-prometheus.monitoring.svc:9090`, unless
`address` says otherwise), Datadog or any web endpoint returning JSON. `successCondition` and `failureCondition` are
expressions on `result`; a metric needs one or the other, or it would always pass. Arguments go into queries, URLs
and headers as `{{args.<name>}}`: one with no value must be given by whatever runs the template.

No credential goes into the template: a token comes from a Secret through an argument, and Datadog reads its keys
from the Secret `secret` names (or the `datadog` Secret in Argo Rollouts' own namespace). It's healthy once written,
naming its metrics.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-analysis
  namespace: default
spec:
  components:
    - name: success-rate
      type: argo-rollouts/v1alpha1/analysis-template
      properties:
        args:
          - name: service
        metrics:
          - name: success-rate
            interval: 1m
            count: 5
            successCondition: result[0] >= 0.95
            failureLimit: 1
            provider:
              prometheus:
                query: sum(rate(http_requests_total{job="{{args.service}}",code!~"5.."}[1m])) / sum(rate(http_requests_total{job="{{args.service}}"}[1m]))
```

Five measurements a minute apart, failing the analysis on the second below 95% success.
