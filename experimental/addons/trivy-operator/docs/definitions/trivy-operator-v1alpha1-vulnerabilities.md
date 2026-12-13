The source reads the latest scan of another Application's component, from the reports Trivy Operator wrote for its
Pods' controllers in `namespace`: the counts per severity, the exposed secrets, when it was last scanned, and each
container's image as it was written, as Trivy read it (`repository`), and by `digest`. `clean` is true while nothing
is at `failOn` or above, or no CRITICAL finding when `failOn` isn't set.

With `failOn` set, the source is refused while the component has findings at that severity or above, naming them,
and so is a component with no Pods or not scanned yet. A refused source keeps the last answer it gave, for five
minutes at a time, so whatever reads it stays where it was rather than taking an image that failed.

The source reads the hub only, as every KubeVela source does for now, so the Application it reads must run its
component on the hub.

## Example

Production takes staging's image, by digest, only while staging's scan has nothing HIGH or worse:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: storefront
  namespace: prod
  annotations: {app.oam.dev/cel-expressions: "true"}
spec:
  sources:
    - name: staging
      type: trivy-operator/v1alpha1/vulnerabilities
      properties:
        app: storefront
        component: web
        namespace: staging
        failOn: HIGH
  components:
    - name: web
      type: webservice
      properties:
        image: '$(source.staging.images[0].repository + "@" + source.staging.images[0].digest)'
        ports:
          - port: 80
```
