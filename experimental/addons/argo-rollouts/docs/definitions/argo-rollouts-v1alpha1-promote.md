The step promotes a Rollout past the pause it waits at, as `kubectl argo rollouts promote` does, then waits until it
has moved on: paused at a later step, or healthy. With `full` it skips every remaining step and analysis, and waits
for healthy. It fails if the Rollout degrades. On a Rollout still progressing it waits for the next pause first, and
on one already healthy there's nothing to promote, so it passes.

It runs `kubectl argo rollouts` in a Job in the Rollout's namespace, under a ServiceAccount allowed to read and patch
that one Rollout. The Job, ServiceAccount, Role and RoleBinding stay, recorded with the Application, and the Job's logs
say what the plugin did. `component` names the component carrying the `rollout` trait; `cluster` the cluster it runs
on, for an Application that deploys elsewhere.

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
      - name: approve
        type: suspend
      - name: promote
        type: argo-rollouts/v1alpha1/promote
        properties:
          component: storefront
          full: true
```

Once someone resumes the workflow, the canary goes straight to the end.
