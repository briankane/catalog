A Spark application on a schedule. Each run is a SparkApplication of its own, named for the schedule and the time it
started, and the last few of each outcome are kept. `template` takes everything the
[application](/addons/catalog/spark-operator/definitions/spark-v1alpha1-application) component does. The component is
healthy once the operator has accepted the schedule; its message gives the next run and how the last one went, and a
failed run doesn't make it unhealthy.

## Example

SparkPi every night at two, Dublin time, never two at once, keeping the last three runs that succeeded.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: nightly
  namespace: spark-jobs
spec:
  components:
    - name: nightly-pi
      type: spark/v1alpha1/scheduled-application
      properties:
        schedule: "0 2 * * *"
        timeZone: Europe/Dublin
        concurrencyPolicy: Forbid
        successfulRunHistoryLimit: 3
        template:
          mainClass: org.apache.spark.examples.SparkPi
          mainApplicationFile: local:///opt/spark/examples/jars/spark-examples.jar
          arguments: ["100"]
```
