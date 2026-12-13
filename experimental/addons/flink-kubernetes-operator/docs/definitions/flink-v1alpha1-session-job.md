The component makes a `FlinkSessionJob` named for itself, which the operator submits to the session cluster
`deployment` names: a [`deployment`](/addons/catalog/flink-kubernetes-operator/definitions/flink-v1alpha1-deployment)
component with `mode: session`, in the same namespace. The operator fetches the jar from its URL, over HTTP or from an
object store the session cluster can read, and uploads it to the cluster, so `local://` is refused: there's no image
of the job's own to hold it.

Its health is the job's, as a `deployment`'s is: healthy while it runs, unhealthy with the operator's message when it
fails, such as when the session cluster isn't there.

## Example

A session cluster, and a job submitted to it from Maven Central:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: analytics
  namespace: analytics
spec:
  components:
    - name: session
      type: flink/v1alpha1/deployment
      properties:
        mode: session
        jobManager:
          cpu: 0.5
        taskManager:
          cpu: 0.5
          slots: 4
    - name: top-speed
      type: flink/v1alpha1/session-job
      dependsOn: [session]
      properties:
        deployment: session
        job:
          jarURI: https://repo1.maven.org/maven2/org/apache/flink/flink-examples-streaming/1.20.3/flink-examples-streaming-1.20.3-TopSpeedWindowing.jar
          parallelism: 2
```
