The trait sends the component's pod logs to Loki, through the Alloy agents, when the addon runs
`logs.collect=selected`. It writes a `PodLogs` named for the component, selecting its pods by the `app.oam.dev/name`
and `app.oam.dev/component` labels KubeVela's workloads put on them, in the component's own namespace. The pods are
untouched, so adding or changing the trait restarts nothing.

Each line carries `job`, the namespace and the component's name unless `job` says otherwise, any `labels` given, and
the `namespace`, `pod`, `container`, `app` and `cluster` Alloy sets from the pod itself, which the trait can't set.
`containers` keeps only the containers named.

`PodLogs` has no status, so the trait reports healthy once it is applied, naming the job to query. The Alloy UI's
`loki.source.podlogs` component lists every target it tails.

## Example

A shop's lines labelled with its team, queried in Loki as `{job="team-web/shop"}`:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: team-web
spec:
  components:
    - name: shop
      type: webservice
      properties:
        image: nginx:1.29
      traits:
        - type: alloy/v1alpha1/pod-logs
          properties:
            labels:
              - name: team
                value: web
```
