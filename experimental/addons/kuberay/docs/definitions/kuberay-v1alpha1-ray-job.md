One run of a Ray program. KubeRay starts a Ray cluster for the job, submits the `entrypoint`, and by default deletes the
cluster once the job finishes, freeing its pods and GPUs. `cluster` takes the same settings as a
`kuberay/v1alpha1/ray-cluster`; `runtimeEnv` brings the job's code and packages.

The component is healthy unless the job fails: starting its cluster, waiting in a queue, running and finished are all a
job doing its job, so a workflow that needs the results waits with the `kuberay/v1alpha1/wait` step. Its message says
where the job is, such as `Running (job RUNNING) on pi-x7k2p`, `Succeeded (job pi-8hx2n)`, or `Failed:` and Ray's reason.

A finished RayJob stays until it is deleted, and never runs twice by itself: to run again, delete it, and KubeVela makes
it again, or rename the component.

A volume's `newClaim` makes the PersistentVolumeClaim it mounts, such as one the job leaves its results on. The claim
belongs to the component, so it outlives the cluster the job shuts down, and goes when the component does. See
[Volumes](/addons/catalog/kuberay/guide#volumes).

## Example

A training script from a zip of the repository, with its packages, on two CPU workers.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: ray-batch
  namespace: ray
spec:
  components:
    - name: train
      type: kuberay/v1alpha1/ray-job
      properties:
        entrypoint: python train.py --epochs 3
        runtimeEnv:
          workingDir: https://github.com/example/jobs/archive/main.zip
          pip: ["torch==2.9.0", "datasets"]
        activeDeadlineSeconds: 3600
        cluster:
          workerGroups:
            - name: cpu
              replicas: 2
              cpu: "2"
              memory: 4Gi
```
