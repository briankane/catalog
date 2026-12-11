The step runs an AnalysisTemplate once, as an AnalysisRun named for it, and passes only if the run does: a gate on
metrics between one environment and the next, with no Rollout needed. It fails on a failed, errored or inconclusive
run, saying which metric. `args` give the template's arguments, over any defaults it has; one left without a value
fails the step before anything runs. An argument's value can come from a Secret.

The run sits in the namespace (and on the cluster) the step names, which is where Argo Rollouts measures it, so the
metrics must be reachable from there. Each run of the step makes a new AnalysisRun, recorded with the Application.

## Example

Check that staging serves the new version for half a minute before deploying to production. Both are namespaces of
one cluster here, and the metric reads the demo app's own `/color` endpoint, so it runs as written once the two
namespaces exist (KubeVela doesn't create a topology's namespace):

```shell
kubectl create namespace staging
kubectl create namespace production
```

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
    - name: serves-yellow
      type: argo-rollouts/v1alpha1/analysis-template
      properties:
        args:
          - name: service
        metrics:
          - name: color
            interval: 10s
            count: 3
            successCondition: result == "yellow"
            failureLimit: 0
            provider:
              web:
                url: http://{{args.service}}.staging.svc:8080/color
                jsonPath: "{$}"
  policies:
    - name: staging
      type: topology
      properties:
        clusters:
          - local
        namespace: staging
    - name: production
      type: topology
      properties:
        clusters:
          - local
        namespace: production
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
          template: serves-yellow
          namespace: staging
          args:
            - name: service
              value: storefront
      - name: deploy-production
        type: deploy
        properties:
          policies:
            - production
```

The template goes to staging with the app, and the analysis runs beside it. It goes to production too, where it does
no harm. Change `yellow` in the image and not in `successCondition`, and the step fails after the first measurement,
leaving production as it was.

Across clusters, the step names the cluster as well, and the template must be on it. This one needs a joined cluster
called `staging` (and one called `production`), with Argo Rollouts and the prometheus addon on staging, and the
[`analysis-template`](/addons/catalog/argo-rollouts/definitions/argo-rollouts-v1alpha1-analysis-template) page's
`success-rate` template applied there:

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
