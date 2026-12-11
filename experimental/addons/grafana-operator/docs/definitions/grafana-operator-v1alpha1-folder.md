The component makes a GrafanaFolder: a folder grafana-operator keeps in Grafana, titled `title` or the component's
name. `parent` nests it in another `folder` component of the same app. A
[`dashboard`](/addons/catalog/grafana-operator/definitions/grafana-operator-v1alpha1-dashboard) goes in it by naming
the component in its `folderRef`.

## Example

A folder for the teams, with one for the orders service inside it:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-folders
  namespace: default
spec:
  components:
    - name: teams
      type: grafana-operator/v1alpha1/folder
      properties:
        title: Teams
    - name: shop-orders
      type: grafana-operator/v1alpha1/folder
      properties:
        title: Orders
        parent: teams
```
