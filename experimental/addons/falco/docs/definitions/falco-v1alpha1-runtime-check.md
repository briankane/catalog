The step watches the Application's pods for Falco alerts for a while after a deploy, a soak before you promote. It
counts the alerts at `failOn` or above (warning by default) that Falco raised for the Application's pods since the
step first ran, or for one `component`, and fails the workflow as soon as one shows. With `onFindings: warn` it waits
out the window and carries on, with the alerts in its message. After a quiet `window` it succeeds.

It reads the counts from Prometheus, where Falcosidekick's metrics carry each alert's Application and component, so it
needs the falco addon with `alerts.enabled` and `monitoring` on, and the prometheus addon. The step runs on the hub
and asks one Prometheus, `prometheusURL`, which must scrape Falcosidekick on every cluster the Application runs on.

Its message names the rules, worst first, with their priority and count, such as `shop: 2 Falco alerts at warning or
above: Package manager in container (Warning) 1, Read sensitive file untrusted (Warning) 1`. The `message` and
`summary` outputs carry the same for a notification step after it.

## Example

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
  workflow:
    steps:
      - name: deploy
        type: deploy
        properties:
          policies: []
      - name: soak
        type: falco/v1alpha1/runtime-check
        properties:
          window: 10m
          failOn: error
```
