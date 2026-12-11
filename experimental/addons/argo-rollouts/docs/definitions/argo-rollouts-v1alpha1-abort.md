The step aborts a Rollout in progress, as `kubectl argo rollouts abort` does: everything goes back to the stable
version, and the Rollout reads as degraded until the next change. It waits until the abort has happened. On a
healthy Rollout there's nothing to abort, and on one already aborted nothing left to do, so it passes.

Like `promote`, it runs `kubectl argo rollouts` in a Job, under a ServiceAccount allowed to read and patch that one
Rollout, and leaves them with the Application.

## Example

Send a canary back if nobody promotes it within a minute:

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
            canary:
              steps:
                - setWeight: 20
                - pause: {}
  workflow:
    steps:
      - name: deploy
        type: deploy
      - name: finished
        type: argo-rollouts/v1alpha1/wait
        timeout: 1m
        properties:
          component: storefront
      - name: give-up
        type: argo-rollouts/v1alpha1/abort
        if: status.finished.timeout
        properties:
          component: storefront
```

The first version goes straight to healthy, as a Rollout's first version always does. Change the image and apply it
again: the canary stops at its pause with a fifth of the pods on the new version, `finished` gives up after a minute,
and `give-up` sends it back. A real canary wants a timeout as long as it should take, pauses and analysis included.

Once the abort has run, the workflow has failed, and KubeVela stops refreshing an Application's status after a failed
workflow: `vela status` keeps showing the trait as paused, where the Rollout itself is degraded.
`kubectl get rollouts.argoproj.io storefront` shows where it is.
