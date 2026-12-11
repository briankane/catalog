The step aborts a Rollout in progress, as `kubectl argo rollouts abort` does: everything goes back to the stable
version, and the Rollout reads as degraded until the next change. It waits until the abort has happened. On a
healthy Rollout there's nothing to abort, and on one already aborted nothing left to do, so it passes.

Like `promote`, it runs `kubectl argo rollouts` in a Job, under a ServiceAccount allowed to read and patch that one
Rollout, and leaves them with the Application.

## Example

Give a canary half an hour to finish, and send it back if it hasn't:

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
      - name: finished
        type: argo-rollouts/v1alpha1/wait
        timeout: 30m
        properties:
          component: storefront
      - name: give-up
        type: argo-rollouts/v1alpha1/abort
        if: status.finished.timeout
        properties:
          component: storefront
```
