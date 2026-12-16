The step runs one fault against the Application's own pods, in its own namespace, for `duration`, then removes it.
`component` and `labels` narrow the pods it may pick, and `mode` and `value` say how many of them: one at random by
default, all of them, a fixed number, or a percentage. Nothing reaches past the Application: a label naming another
Application or component is refused, and so is a `custom` spec with a selector of its own.

While the fault runs, the step says how many pods it reached. It passes once Chaos Mesh has recovered every pod, and
fails if Chaos Mesh selected no pods, or the fault reached none by its end, with Chaos Mesh's reason. A pod or
container kill is over the moment it lands, so the step passes once every pod is ready again, the killed ones
replaced, and `duration` is how long a `statusCheck` keeps checking. The fault, and
the health check with it, is deleted when the step ends, pass or fail, so a rerun of the workflow starts clean.

`statusCheck` runs an HTTP check from Chaos Mesh's controller for as long as the fault lasts. Once it fails
`failureThreshold` times in a row, the step stops the fault and fails, so a bad experiment never outlives the proof
that it hurt. With `onFailure: warn` the fault runs its course and the step passes, saying the check failed.

Later steps can read `message`, `injected` (how many pods the fault reached) and `checkResult` (`held`, `failed` or
`none`) through `outputs`.

Chaos Mesh injects only into namespaces annotated `chaos-mesh.org/inject=enabled` while the addon's
`filterNamespaces` is on, as it is by default. A step against a namespace without it fails, naming the command that
adds it. For pods an Application deploys to another cluster, `cluster` says which; Chaos Mesh must run there too.

## Examples

Kill half of the web component's pods for two minutes, with an HTTP check on its Service the whole time:

```yaml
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
        image: nginx:1.27
        ports:
          - port: 80
            expose: true
      traits:
        - type: scaler
          properties:
            replicas: 4
  workflow:
    steps:
      - name: deploy
        type: apply-component
        properties:
          component: web
      - name: kill-half
        type: chaos-mesh/v1alpha1/experiment
        properties:
          component: web
          fault:
            pod: {}
          mode: fixed-percent
          value: 50
          duration: 2m
          statusCheck:
            url: http://web.shop.svc.cluster.local
```

Add 200ms of latency, give or take 50ms, to every call the api component makes to its database outside the cluster:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders
  namespace: orders
spec:
  components:
    - name: api
      type: webservice
      properties:
        image: ghcr.io/example/orders-api:1.4.0
  workflow:
    steps:
      - name: deploy
        type: apply-component
        properties:
          component: api
      - name: slow-database
        type: chaos-mesh/v1alpha1/experiment
        properties:
          component: api
          fault:
            network:
              action: delay
              delay:
                latency: 200ms
                jitter: 50ms
              externalTargets:
                - orders-db.example.com
          mode: all
          duration: 5m
```
