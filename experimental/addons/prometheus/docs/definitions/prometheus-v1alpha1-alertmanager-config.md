The component makes an AlertmanagerConfig: receivers, each sending to Slack, a webhook, PagerDuty or email, and the
route that picks one. Alertmanager only routes alerts labelled with the config's own namespace through it, so each
team's Application sends its own alerts without touching anyone else's. `matchers` narrow it further, by any of the
alert's labels, such as `severity`.

Every URL, key and password is read from a Secret in the Application's namespace, named in the receiver, never from
the Application. The status names the Alertmanager that took the config; one that can't read a Secret's key refuses
it, which turns the component unhealthy with the reason.

## Example

Critical alerts from the namespace to the team's Slack channel. The `slack-webhook` Secret holds the incoming
webhook's URL under `url`:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-alerting
  namespace: default
spec:
  components:
    - name: shop-alerts
      type: prometheus/v1alpha1/alertmanager-config
      properties:
        receivers:
          - name: team-slack
            slack:
              secret: slack-webhook
              channel: '#shop-alerts'
        route:
          receiver: team-slack
          groupBy: [alertname]
          matchers:
            - label: severity
              value: critical
```
