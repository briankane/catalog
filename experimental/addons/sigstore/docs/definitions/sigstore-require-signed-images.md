The application policy gives every component of the Application that lists it the `signed-images` trait, after its
own traits, so its pods are checked against the image policy named. A component that already has the trait keeps its
own. Only components of a type that runs pods get it: `componentTypes`, by default `webservice`, `worker`, `task`,
`cron-task`, `daemon` and `statefulset`.

The addon installs it with `appPolicy=true`. It needs KubeVela's `EnableApplicationScopedPolicies` feature gate.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: payments
  namespace: payments
spec:
  components:
    - name: api
      type: webservice
      properties:
        image: ghcr.io/acme/payments-api:1.4.0
  policies:
    - name: signed
      type: sigstore-require-signed-images
      properties:
        policy: platform-signed
```
