The step runs an AnalysisTemplate once, as an AnalysisRun named for it, and passes only if the run does: a gate on
metrics between one environment and the next, with no Rollout needed. It fails on a failed, errored or inconclusive
run, saying which metric. `args` give the template's arguments, over any defaults it has; one left without a value
fails the step before anything runs. An argument's value can come from a Secret.

The run sits in the namespace (and on the cluster) the step names, which is where Argo Rollouts measures it, so the
metrics must be reachable from there. Each run of the step makes a new AnalysisRun, recorded with the Application.

## Example

Check staging's success rate for five minutes before deploying to production:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: default
spec:
  components:
    - name: storefront
      type: webservice
      properties:
        image: argoproj/rollouts-demo:yellow
        ports:
          - port: 8080
            expose: true
  policies:
    - name: staging
      type: topology
      properties:
        clusters:
          - staging
    - name: production
      type: topology
      properties:
        clusters:
          - production
  workflow:
    steps:
      - name: deploy-staging
        type: deploy
        properties:
          policies:
            - staging
      - name: staging-healthy
        type: argo-rollouts/v1alpha1/analysis
        properties:
          template: success-rate
          cluster: staging
          args:
            - name: service
              value: storefront
      - name: deploy-production
        type: deploy
        properties:
          policies:
            - production
```

`success-rate` is an [`analysis-template`](/addons/catalog/argo-rollouts/definitions/argo-rollouts-v1alpha1-analysis-template)
on the staging cluster.
