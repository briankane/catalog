A Spark application component is healthy while it runs, so a workflow moves on once it is applied. This step holds
the workflow until the SparkApplication completes, and fails it, with Spark's reason, if it fails or can't be
submitted. While it waits it says why: the SparkApplication isn't there yet, it waits in a queue, or it runs, with its
executors. Once it passes, the step's `state`, `sparkApplicationId` and `terminationTime` are there for later steps'
`inputs`.

Give the step a `timeout` longer than the run can take. For a run an Application deploys to another cluster, `cluster`
says which.

## Example

Run the ETL job, wait for it to finish, then deploy the service that reads what it wrote.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: spark-jobs
spec:
  components:
    - name: spark
      type: spark/v1alpha1/service-account
    - name: etl
      type: spark/v1alpha1/application
      properties:
        mainClass: org.apache.spark.examples.SparkPi
        mainApplicationFile: local:///opt/spark/examples/jars/spark-examples.jar
        arguments: ["200"]
    - name: report
      type: webservice
      properties:
        image: nginx:1.27
        ports:
          - port: 80
  workflow:
    steps:
      - name: access
        type: apply-component
        properties:
          component: spark
      - name: etl
        type: apply-component
        properties:
          component: etl
      - name: wait-for-etl
        type: spark/v1alpha1/wait
        timeout: 30m
        properties:
          application: etl
      - name: report
        type: apply-component
        properties:
          component: report
```
