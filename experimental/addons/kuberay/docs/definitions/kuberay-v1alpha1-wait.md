A RayJob component is healthy while it runs, so a workflow moves on once the job is applied. This step holds the
workflow until the RayJob succeeds, and fails it, with Ray's reason, if the job fails or is stopped. While it waits it
says why: the RayJob isn't there yet, its cluster is starting, it waits in a queue, or it runs. Once the job succeeds,
the step's `result` carries its `jobId`, `message` and `dashboardURL` for later steps.

Give the step a `timeout` longer than the job can take. For a job an Application deploys to another cluster, `cluster`
says which.

## Example

Run a job, wait for it, then pass its id to a notification.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: ray-pipeline
  namespace: ray
spec:
  components:
    - name: pi
      type: kuberay/v1alpha1/ray-job
      properties:
        entrypoint: python -c "import ray; ray.init(); print(ray.cluster_resources())"
  workflow:
    steps:
      - name: run
        type: apply-component
        properties:
          component: pi
      - name: wait-for-pi
        type: kuberay/v1alpha1/wait
        timeout: 1h
        properties:
          name: pi
        outputs:
          - name: pi-job
            valueFrom: result.jobId
      - name: notify
        type: print-message-in-status
        inputs:
          - from: pi-job
            parameterKey: message
```
