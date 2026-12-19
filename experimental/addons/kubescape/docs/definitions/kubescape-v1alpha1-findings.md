The source reads the latest Kubescape scans of another Application's component on the hub: the posture scan of each of
its Deployments, StatefulSets, DaemonSets and CronJobs, and the vulnerability scan of each container's image. It gives
the failed controls by severity and by ID, the vulnerabilities by severity, each image by digest, and `clean`: no
finding at or above `failOn`, or no critical one.

With `failOn` set, the source is refused while a finding at or above it stands, so whatever reads it keeps its last
clean answer: a promotion waits on a fixed image, and a gate holds until the scan comes back clean. It is refused, too,
while Kubescape hasn't scanned one of the component's workloads, and for a component with no workload at all.

It reads from the hub, in `namespace` or the reading Application's own, so it needs read access to the workloads and to
the scan summaries there, which the built-in `view` role gives. An answer is kept for five minutes, and a read that
fails keeps the last one.

## Example

Production takes staging's image, by digest, only while staging's scans have nothing high or worse:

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
      type: kubescape/v1alpha1/findings
      properties:
        app: storefront
        component: web
        namespace: staging
        failOn: high
  components:
    - name: web
      type: webservice
      properties:
        image: '$(source.staging.images[0].digest)'
        ports:
          - port: 80
```
