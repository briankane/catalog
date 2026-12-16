The trait runs a fault against its component's own pods on a cron schedule, in the time zone the addon's `timezone`
sets (UTC by default): a standing game day, such as killing one pod every weekday morning. Each run is a fault of its
own that Chaos Mesh recovers after `duration`; pod kill and container kill need no recovery, so they take none. The
pods are the component's, in the Application's namespace, narrowed by `labels`, and nothing reaches past them.

`concurrencyPolicy: Forbid`, the default, skips a run while the last one's fault is still on. `paused: true` stops new
runs and keeps the Schedule. The trait is healthy once its Schedule exists, and says when it last ran and how many runs
are on. How each run went is in the Chaos Dashboard, under Experiments.

Chaos Mesh injects only into namespaces annotated `chaos-mesh.org/inject=enabled` while the addon's
`filterNamespaces` is on, as it is by default.

## Examples

Kill one of the checkout component's pods at 10:00 every weekday:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: checkout
      type: webservice
      properties:
        image: ghcr.io/example/checkout:2.1.0
      traits:
        - type: scaler
          properties:
            replicas: 3
        - type: chaos-mesh/v1alpha1/schedule
          properties:
            schedule: "0 10 * * 1-5"
            fault:
              pod: {}
```

Have one of the search component's pods answer every request with a 503 for ten minutes, every hour:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: catalogue
  namespace: shop
spec:
  components:
    - name: search
      type: webservice
      properties:
        image: ghcr.io/example/search:3.0.2
        ports:
          - port: 8080
      traits:
        - type: chaos-mesh/v1alpha1/schedule
          properties:
            schedule: "@hourly"
            fault:
              http:
                port: 8080
                action: replace
                replace:
                  code: 503
            duration: 10m
```
