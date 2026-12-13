What a namespace needs to run Spark: a service account for its drivers and Connect servers, and a Role that lets them
start and stop their executors, with the ConfigMaps, services and volume claims those need, in that namespace and
nowhere else. The application and connect components run as `spark` unless they name another.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: spark-access
  namespace: spark-jobs
spec:
  components:
    - name: spark
      type: spark/v1alpha1/service-account
      properties:
        imagePullSecrets: ["registry"]
```
