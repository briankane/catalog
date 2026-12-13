A Spark Connect server the operator keeps up, with its executors, for notebooks and applications to attach to over
gRPC. Once it is ready, its message and details give the address to connect to, `sc://` then its service, namespace
and port 15002. The operator makes the server's pod once: to apply a change to `server`, delete its pod. The server
runs as the namespace's [service-account](/addons/catalog/spark-operator/definitions/spark-v1alpha1-service-account).

## Example

A server with two executors that can grow to eight.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: notebook
  namespace: analytics
spec:
  components:
    - name: spark
      type: spark/v1alpha1/service-account
    - name: notebook
      type: spark/v1alpha1/connect
      dependsOn: ["spark"]
      properties:
        server:
          memory: 2g
        executor:
          instances: 2
        dynamicAllocation:
          minExecutors: 1
          maxExecutors: 8
        sparkConf:
          spark.sql.shuffle.partitions: "64"
```
