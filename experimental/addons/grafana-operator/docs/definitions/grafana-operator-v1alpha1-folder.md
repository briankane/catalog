The component makes a GrafanaFolder: a folder grafana-operator keeps in Grafana, titled `title` or the component's
name. `parent` nests it in another `folder` component of the same app. A
[`dashboard`](/addons/catalog/grafana-operator/definitions/grafana-operator-v1alpha1-dashboard) goes in it by naming
the component in its `folderRef`.

## Example

A team folder with a folder for one service inside it:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-folders
  namespace: default
spec:
  components:
    - name: shop
      type: grafana-operator/v1alpha1/folder
      properties:
        title: Shop
    - name: shop-orders
      type: grafana-operator/v1alpha1/folder
      properties:
        title: Orders
        parent: shop
```
