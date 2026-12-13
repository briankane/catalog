The step reads an Application into its outputs, for later steps to hand on, and says in its message whether it found
it: `Application read successfully` or `Application not found`. A missing Application doesn't fail the step, so a later
step can branch on the message.

## Example

Create the shop only when it isn't there yet:

```yaml
apiVersion: core.oam.dev/v1alpha1
kind: WorkflowRun
metadata:
  name: shop-once
  namespace: shop
spec:
  workflowSpec:
    steps:
      - name: check
        type: read-app
        properties:
          name: shop
      - name: create
        type: apply-app
        if: status.check.message == "Application not found"
        properties:
          data:
            apiVersion: core.oam.dev/v1beta1
            kind: Application
            metadata:
              name: shop
            spec:
              components:
                - name: web
                  type: webservice
                  properties:
                    image: nginx:1.29
```

`namespace` defaults to the run's, `shop`.
