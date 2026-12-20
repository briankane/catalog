The step fetches images or files onto Dragonfly's seed peers, or every node, through the manager's open API, and
waits until they are there, so the pods a later step deploys start from peers rather than the registry. It runs a Job
in the Application's namespace that signs in with the token in the Secret `dragonfly-preheat` there, read by
reference; the addon generates it in `vela-system`. In another namespace the Job needs a copy of the Secret, and the
namespace the label `dragonfly.oam.dev/preheat: "true"`.

Images are named as pods name them, with a tag, a digest or neither (`latest`). Files are http or https URLs; a
presigned URL's changing query parameters go in `filteredQueryParams`. Each run of the step is a Job of its own, which
Kubernetes removes an hour after it finishes. The step fails naming the Job's log when a preheat fails or outlasts
`timeout`.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: vela-system
spec:
  components:
    - name: api
      type: webservice
      properties:
        image: ghcr.io/acme/shop-api:2.3.0
  workflow:
    steps:
      - name: preheat
        type: dragonfly/v1alpha1/preheat
        properties:
          images:
            - ghcr.io/acme/shop-api:2.3.0
          scope: all-peers
      - name: deploy
        type: deploy
```
