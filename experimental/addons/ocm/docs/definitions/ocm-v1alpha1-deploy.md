The step deploys components to the clusters an `ocm/v1alpha1/placement` component chose. It waits while OCM is still
choosing, saying why (`NotAllDecisionsScheduled (1 cluster chosen so far)`), fails on a misconfigured Placement, and
fails on a choice of no clusters unless `allowEmpty` says that's fine. Each chosen cluster must be one KubeVela can
reach: the ocm addon registers those its own Placement selects, and the step names any it chose that isn't
registered, rather than deploying to some of them.

It deploys `components`, never the placement itself, with the Application's override `policies` on the way, into
`namespace` on each cluster when given. The choice is read when the step runs: a cluster OCM adds or drops later is
deployed to, or cleaned up, the next time the workflow runs.

## Example

The `web` component to the clusters `edge` chose, one replica on each:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: edge
      type: ocm/v1alpha1/placement
      properties:
        labels:
          tier: edge
    - name: web
      type: webservice
      properties:
        image: nginx:1.29
  policies:
    - name: small
      type: override
      properties:
        components:
          - name: web
            traits:
              - type: scaler
                properties:
                  replicas: 1
  workflow:
    steps:
      - name: place
        type: apply-component
        properties:
          component: edge
      - name: deploy
        type: ocm/v1alpha1/deploy
        properties:
          placement: edge
          components: [web]
          policies: [small]
```
