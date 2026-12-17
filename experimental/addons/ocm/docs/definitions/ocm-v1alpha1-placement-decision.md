The source reads which clusters an OCM `Placement` chose, sorted, each once: `clusters`, their `count`, and the
`placement`. It reads the `PlacementDecision`s OCM writes on the hub, in the Application's own namespace only: KubeVela's controller
makes the read, not the Application's user, so it never reaches another team's namespace.
Before OCM has chosen, `clusters` is empty.

A step's `forEach` takes `clusters` to run once per cluster, which suits work that differs by cluster, such as a
per-cluster config. To deploy the same components everywhere it chose, the `ocm/v1alpha1/deploy` step is simpler. A
read is cached for 30 seconds, and a failed read serves the last good one. Reading a source needs KubeVela's
`EnableCelExpressions` feature gate and the Application's `app.oam.dev/cel-expressions` annotation.

## Example

The `web` component to each cluster `edge` chose, a step per cluster:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
  annotations: {app.oam.dev/cel-expressions: "true"}
spec:
  sources:
    - name: chosen
      type: ocm/v1alpha1/placement-decision
      properties:
        placement: edge
  components:
    - name: web
      type: webservice
      properties:
        image: nginx:1.29
  workflow:
    steps:
      - name: per-cluster
        type: step-group
        forEach:
          items: '$(source.chosen.clusters)'
        subSteps:
          - name: deploy
            type: apply-component
            properties:
              component: web
              cluster: '$(each.item)'
```
