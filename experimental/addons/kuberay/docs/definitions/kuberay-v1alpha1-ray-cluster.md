A Ray cluster that stays up: a head, which runs Ray's scheduler, the dashboard and the job server, and groups of
workers, each group one size. Submit jobs to it, connect a Ray client, or work in it from a notebook. With
`autoscaling`, Ray's autoscaler starts workers as tasks wait for them, up to each group's `maxReplicas`, and stops them
when they sit idle.

The component is healthy once the head and every worker are ready. Its message counts what is up, such as
`Ready: 2 workers (0 to 4), 3 CPU`, and its details name the head's Service and the dashboard on it, port 8265. Reach
the dashboard with `kubectl port-forward`; `auth: token`, the default, asks for the token KubeRay keeps in a Secret named
for the cluster, or in the Secret `authSecret` names. Prometheus needs that token too: see
[Metrics](/addons/catalog/kuberay/guide#metrics).

With `autoscaling`, KubeVela's next apply puts each group's `replicas` back where the autoscaler moved them: add the
[apply-once policy](/addons/catalog/kuberay/guide#autoscaling-and-kubevelas-re-applies) on `spec.workerGroupSpecs`.

A volume's `newClaim` makes the PersistentVolumeClaim it mounts, deleted with the component; `claim` mounts one that is
already there, or that another component makes. See [Volumes](/addons/catalog/kuberay/guide#volumes).

## Example

A head on its own node pool and one group of GPU workers, which the autoscaler runs from none to four.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: ray-gpu
  namespace: ray
spec:
  components:
    - name: gpu-lab
      type: kuberay/v1alpha1/ray-cluster
      properties:
        image: rayproject/ray:2.61.0-gpu
        head:
          cpu: "2"
          memory: 8Gi
        workerGroups:
          - name: gpu
            replicas: 0
            maxReplicas: 4
            cpu: "4"
            memory: 16Gi
            gpu: 1
            tolerations:
              - key: nvidia.com/gpu
                operator: Exists
                effect: NoSchedule
        autoscaling:
          idleTimeoutSeconds: 300
  policies:
    - name: ray-workers-once
      type: apply-once
      properties:
        enable: true
        rules:
          - selector:
              componentNames: ["gpu-lab"]
            strategy:
              affect: onStateKeep
              path: ["spec.workerGroupSpecs"]
```
