The trait preheats every image the component's pods use, init containers too, onto Dragonfly's seed peers or every
node, before KubeVela applies the component: a Job runs first, and the component waits until it has succeeded. It
applies to Deployments, StatefulSets, DaemonSets, Jobs and CronJobs.

The Job runs in the Application's namespace and signs in with the token in the Secret `dragonfly-preheat` there, read
by reference; the addon generates it in `vela-system`. In another namespace the Job needs a copy of the Secret, and the
namespace the label `dragonfly.oam.dev/preheat: "true"`. It is named for the images it preheats, so a new image is a
new Job. The trait's status says when the images are there, or why the Job failed.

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
      traits:
        - type: dragonfly/v1alpha1/preheat-images
          properties:
            scope: all-peers
```
