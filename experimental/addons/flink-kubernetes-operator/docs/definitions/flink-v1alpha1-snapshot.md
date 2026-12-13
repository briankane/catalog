The step makes a `FlinkStateSnapshot` named for the job and the step's run, and the operator takes a savepoint, or a
checkpoint, of the job now. The step waits until it completes, and fails with the operator's error if it fails or is
abandoned; the step's `timeout` bounds the wait. Each run of the step takes a snapshot of its own.

A savepoint goes to `path`, or the job's `savepointsDir` when `path` is empty. Once complete, the step's `path` field
holds where it went, for a later job to start from with `job.initialSavepointPath`, through the step's `outputs`.

## Example

A savepoint of the job once it is up, on a volume every Flink pod mounts:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: fraud
  namespace: streaming
spec:
  components:
    - name: flink-data
      type: k8s-objects
      properties:
        objects:
          - apiVersion: v1
            kind: PersistentVolumeClaim
            metadata:
              name: flink-data
            spec:
              accessModes: [ReadWriteOnce]
              resources:
                requests:
                  storage: 1Gi
    - name: fraud-detector
      type: flink/v1alpha1/deployment
      properties:
        job:
          jarURI: local:///opt/flink/examples/streaming/StateMachineExample.jar
          parallelism: 2
          upgradeMode: savepoint
        checkpoints:
          dir: file:///flink-data/checkpoints
        savepointsDir: file:///flink-data/savepoints
        jobManager:
          cpu: 0.5
        taskManager:
          cpu: 0.5
          slots: 2
        podTemplate:
          spec:
            securityContext:
              fsGroup: 9999
            containers:
              - name: flink-main-container
                volumeMounts:
                  - name: flink-data
                    mountPath: /flink-data
            volumes:
              - name: flink-data
                persistentVolumeClaim:
                  claimName: flink-data
  workflow:
    steps:
      - name: storage
        type: apply-component
        properties:
          component: flink-data
      - name: deploy
        type: apply-component
        properties:
          component: fraud-detector
      - name: savepoint
        type: flink/v1alpha1/snapshot
        timeout: 10m
        outputs:
          - name: savepoint-path
            valueFrom: path
        properties:
          deployment: fraud-detector
```

A `ReadWriteOnce` volume suits one node, as on a laptop; across nodes, use an object store or a `ReadWriteMany` volume.

Moving a job that is already running to `upgradeMode: savepoint` takes a savepoint of the running job first, so the
directories must already be reachable from it: add the volume in one change and the upgrade mode in the next.
