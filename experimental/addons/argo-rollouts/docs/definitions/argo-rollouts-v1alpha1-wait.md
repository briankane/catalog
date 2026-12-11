The step waits until a Rollout is healthy, and fails if it degrades, so the next step runs on a finished rollout.
`until: Paused` also stops at a pause waiting for a promote, ahead of a `suspend` or a `promote` step; a Rollout that
finishes without pausing passes too.

It never takes a status from before the latest change: straight after an image change, Argo Rollouts can still
report the old version healthy for a moment, and the step waits until it has seen the change. Its message says where
the Rollout is while it waits. The step's own `timeout` bounds it.

## Example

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
      traits:
        - type: argo-rollouts/v1alpha1/rollout
          properties:
            replicas: 5
  workflow:
    steps:
      - name: deploy
        type: deploy
      - name: canary-paused
        type: argo-rollouts/v1alpha1/wait
        properties:
          component: storefront
          until: Paused
```
