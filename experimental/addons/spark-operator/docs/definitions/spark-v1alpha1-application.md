A run of a Spark application: the operator submits it, the driver starts its executors, and the operator follows the
run to the end. The component is healthy unless the run fails, and its message says where the run is. Changing any
field runs it again. Each namespace that runs Spark needs a [service-account](/addons/catalog/spark-operator/definitions/spark-v1alpha1-service-account)
component, which the driver runs as.

A volume `from: newClaim` makes the PersistentVolumeClaim it mounts, deleted with the component, for this run to write
and later components to read: see
[Volumes and the claims a run makes](/addons/catalog/spark-operator/guide#volumes-and-the-claims-a-run-makes).

## Examples

SparkPi from the examples jar in the Spark image, on two executors, with the namespace's service account beside it.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: batch
  namespace: spark-jobs
spec:
  components:
    - name: spark
      type: spark/v1alpha1/service-account
    - name: spark-pi
      type: spark/v1alpha1/application
      dependsOn: ["spark"]
      properties:
        mainClass: org.apache.spark.examples.SparkPi
        mainApplicationFile: local:///opt/spark/examples/jars/spark-examples.jar
        arguments: ["1000"]
        executor:
          instances: 2
```

A PySpark job whose script comes from a ConfigMap, reading S3 with keys from a Secret by reference, retried twice if
it fails.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: etl
  namespace: spark-jobs
spec:
  components:
    - name: etl
      type: spark/v1alpha1/application
      properties:
        type: Python
        mainApplicationFile: local:///opt/app/etl.py
        arguments: ["--date", "2026-12-13"]
        volumes:
          - name: app
            mountPath: /opt/app
            from:
              configMap: etl-script
        hadoopConf:
          fs.s3a.endpoint: http://seaweedfs-s3.storage:8333
          fs.s3a.path.style.access: "true"
        deps:
          packages: ["org.apache.hadoop:hadoop-aws:3.4.1"]
        driver:
          memory: 1g
          env:
            - name: AWS_ACCESS_KEY_ID
              secret: {name: s3, key: access-key}
            - name: AWS_SECRET_ACCESS_KEY
              secret: {name: s3, key: secret-key}
        executor:
          instances: 3
          memory: 2g
          env:
            - name: AWS_ACCESS_KEY_ID
              secret: {name: s3, key: access-key}
            - name: AWS_SECRET_ACCESS_KEY
              secret: {name: s3, key: secret-key}
        restartPolicy:
          type: OnFailure
          onFailureRetries: 2
          onFailureRetryInterval: 30
```
