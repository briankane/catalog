The component registers a Grafana that grafana-operator didn't deploy, such as Grafana Cloud or one a chart of yours
runs, as an external Grafana. `labels` are what the other definitions' `instanceSelector` picks it by. The grafana
addon's own Grafana is registered already, as `addons.oam.dev/grafana: "true"`, so that label is refused here.

grafana-operator signs in either as an admin, with a username and password from a Secret, or with a service account
token from a Secret, in the app's namespace. Its status gives Grafana's version once the operator reaches it, or the
operator's error when it can't.

## Example

A Grafana Cloud stack, with a service account token in the Secret `grafana-cloud`, and a dashboard put into it:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: grafana-cloud
  namespace: default
spec:
  components:
    - name: cloud
      type: grafana-operator/v1alpha1/instance
      properties:
        url: https://example.grafana.net
        labels:
          grafana: cloud
        auth:
          apiKey:
            secretRef:
              name: grafana-cloud
    - name: cloud-node-exporter
      type: grafana-operator/v1alpha1/dashboard
      properties:
        source:
          grafanaCom:
            id: 1860
        instanceSelector:
          grafana: cloud
```
