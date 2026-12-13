The step applies an Application and waits until it's running at the generation it applied, so the next step sees the
release in place rather than one still rolling out. Give the Application inline as `data`, or keep its manifest in a
ConfigMap and point `ref` at it; one of the two.

The Application keeps its own namespace when it names one, and otherwise lands in the run's. Applying it again with a
changed spec bumps its generation, and the step waits for KubeVela to catch up with that one, not an earlier one that
happened to be running.

## Example

Release the shop from a manifest kept in a ConfigMap, so the run stays the same from release to release:

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: shop-release
  namespace: releases
data:
  application: |
    apiVersion: core.oam.dev/v1beta1
    kind: Application
    metadata:
      name: shop
      namespace: shop
    spec:
      components:
        - name: web
          type: webservice
          properties:
            image: nginx:1.29
---
apiVersion: core.oam.dev/v1alpha1
kind: WorkflowRun
metadata:
  name: release-shop
  namespace: releases
spec:
  workflowSpec:
    steps:
      - name: deploy
        type: apply-app
        properties:
          ref:
            name: shop-release
```

`ref.namespace` defaults to the run's, `releases`, and `ref.key` to `application`.
