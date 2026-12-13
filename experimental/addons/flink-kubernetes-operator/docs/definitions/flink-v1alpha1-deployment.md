The component makes a `FlinkDeployment` named for itself, in the Application's namespace, and the operator runs a
Flink cluster from it: a JobManager Deployment, its TaskManager pods, and a `<name>-rest` Service on port 8081 that
serves Flink's REST API and web UI.

With `job`, the default `mode: application`, the cluster runs that one job and goes when the job does. With
`mode: session` it runs no job of its own, and
[`session-job`](/addons/catalog/flink-kubernetes-operator/definitions/flink-v1alpha1-session-job) components submit
jobs to it.

Unless `serviceAccount` names one of yours, it also makes a ServiceAccount, Role and RoleBinding named
`<name>-flink`, with what a JobManager needs in its namespace: making the TaskManager pods and, with
`highAvailability`, keeping its leader in ConfigMaps. Whoever applies the Application needs those rights too.

Its health is the job's: healthy while it runs (or once it has finished, or while suspended), unhealthy with the
operator's message when it fails or is rolled back, and waiting while the operator hasn't seen the latest change. A
session cluster is healthy once its JobManager is ready. The status details carry the lifecycle state, the job's
state and id, the last savepoint the operator took, and the REST address.

`monitoring` turns on Flink's Prometheus reporter on port 9249 and adds a PodMonitor for the
[prometheus addon](/addons/catalog/prometheus/). `volcanoQueue` has Volcano schedule every pod in a queue, each on
its own: Flink has no Volcano integration, so that's not gang scheduling. Kueue has none either.

## Examples

The state machine example that ships in the `flink:1.20` image, on two task slots:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: fraud
  namespace: streaming
spec:
  components:
    - name: fraud-detector
      type: flink/v1alpha1/deployment
      properties:
        job:
          jarURI: local:///opt/flink/examples/streaming/StateMachineExample.jar
          parallelism: 2
        jobManager:
          cpu: 0.5
        taskManager:
          cpu: 0.5
          slots: 2
```

The same job, upgraded from its latest checkpoint, with checkpoints and savepoints kept in an S3 bucket through the
S3 plugin that ships in the image, reached with the pods' cloud identity (IRSA on EKS, say), and the operator's autoscaler setting each operator's parallelism. The image is
pinned to the patch release the plugin's file is named for:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: fraud
  namespace: streaming
spec:
  components:
    - name: fraud-detector
      type: flink/v1alpha1/deployment
      properties:
        image: flink:1.20.3
        flinkVersion: v1_20
        job:
          jarURI: local:///opt/flink/examples/streaming/StateMachineExample.jar
          parallelism: 2
          upgradeMode: last-state
        checkpoints:
          dir: s3://flink/checkpoints
          interval: 30s
        savepointsDir: s3://flink/savepoints
        highAvailability: true
        autoscaler:
          targetUtilization: 0.6
        env:
          - name: ENABLE_BUILT_IN_PLUGINS
            value: flink-s3-fs-presto-1.20.3.jar
```
