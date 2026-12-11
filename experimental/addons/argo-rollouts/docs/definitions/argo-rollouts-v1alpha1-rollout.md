The trait puts the component's Deployment under an Argo Rollouts Rollout of the same name. The Rollout reads its pod
template from the Deployment (`workloadRef`) and runs the pods itself, scaling the Deployment down as its own come
up, so adding the trait to a running app leaves no gap. A new version of the Deployment's template is a new rollout:
`canary` steps it across (by pod count, or by traffic with `trafficRouting`), `blueGreen` brings it up whole on a
`<name>-preview` Service and switches the component's own Service over on a promote.

It goes on Deployments, so on a `webservice`, and refuses to sit beside a trait that sets the Deployment's replicas
(`scaler`, `hpa`, `cpuscaler`, the keda addon's autoscalers): `autoscaling` scales the Rollout instead. Taking the
trait off is an outage unless the Deployment is scaled up first: see
[Taking the trait off](/addons/catalog/argo-rollouts/guide#taking-the-trait-off).

Its status follows the Rollout, and counts a pause as healthy, so the `deploy` step can finish while a canary waits
for a promote; `vela status` says where it waits. A status from before the latest change to the Deployment never
counts.

## Example

A canary moving traffic through the Gateway API, checking the new version answers before it goes past a fifth. The
Gateway comes from the envoy-gateway addon's `gateway` component in the same Application, so enable that addon too,
and the check is an [`analysis-template`](/addons/catalog/argo-rollouts/definitions/argo-rollouts-v1alpha1-analysis-template)
beside it, since a Rollout naming a template that doesn't exist is refused as invalid:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: default
spec:
  components:
    - name: eg
      type: envoy-gateway/v1alpha1/gateway
    - name: canary-answers
      type: argo-rollouts/v1alpha1/analysis-template
      properties:
        metrics:
          - name: answers
            interval: 10s
            count: 3
            successCondition: result != ""
            failureLimit: 0
            provider:
              web:
                url: http://storefront-canary.default.svc:8080/color
                jsonPath: "{$}"
    - name: storefront
      type: webservice
      properties:
        image: argoproj/rollouts-demo:blue
        ports:
          - port: 8080
            expose: true
      traits:
        - type: argo-rollouts/v1alpha1/rollout
          properties:
            replicas: 3
            canary:
              steps:
                - setWeight: 20
                - analysis:
                    templates:
                      - name: canary-answers
                - setWeight: 50
                - pause:
                    duration: 5m
              trafficRouting:
                gatewayAPI:
                  gateway: eg
                  hostnames:
                    - shop.example.com
                  port: 8080
  policies:
    - name: keep-route-weights
      type: apply-once
      properties:
        enable: true
        rules:
          - selector:
              componentNames:
                - storefront
              resourceTypes:
                - HTTPRoute
            strategy:
              path:
                - spec.rules
              affect: onStateKeep
```

The trait renders the HTTPRoute over the component's Service and a `storefront-canary` Service, all on the stable
version, and Argo Rollouts moves the weights between them as the steps go. The `apply-once` policy keeps KubeVela
from putting the weights back while it does: without it, every reconcile resets the route to all-stable mid-canary.
Needs the addon's `gatewayAPI` parameter.

A blue-green that waits for a promote before going live:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: billing
  namespace: default
spec:
  components:
    - name: invoices
      type: webservice
      properties:
        image: argoproj/rollouts-demo:blue
        ports:
          - port: 8080
            expose: true
      traits:
        - type: argo-rollouts/v1alpha1/rollout
          properties:
            strategy: blueGreen
            replicas: 2
            blueGreen:
              port: 8080
```

The new version comes up on `invoices-preview`, and `invoices` keeps serving the old one until a promote.
