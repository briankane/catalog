The trait asks for GPUs the way the device plugin hands them out: a limit of `count` on `resource` in one container
(the one named as the component, or `container`), which the scheduler only places on a node advertising that many
free. `resource` is `nvidia.com/gpu` for a whole GPU, or a share of one when the addon's `sharing` is on; under the
mixed MIG strategy it's the profile's own name, such as `nvidia.com/mig-1g.10gb`.

It also tolerates the `nvidia.com/gpu:NoSchedule` taint GPU node pools usually carry (`tolerate: false` leaves that
out), and turns `products` and `minMemory` into node affinity on the labels GPU feature discovery puts on each GPU
node: `nvidia.com/gpu.product`, the model with its spaces as hyphens, and `nvidia.com/gpu.memory`, in MiB. See what
a node carries with:

```shell
kubectl get node <node> -o json | jq '.metadata.labels | with_entries(select(.key | startswith("nvidia.com/gpu.")))'
```

Its status says what each pod asks for. A trait's status can't see the pods, so a pod no GPU node can take shows on
the workload instead, Pending with `Insufficient nvidia.com/gpu` (or `didn't match Pod's node affinity`) in its
events.

## Example

A search service on an A100 or H100 with at least 40 GiB, and a nightly re-index on one MIG slice:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: vector-search
  namespace: default
spec:
  components:
    - name: vector-search
      type: webservice
      properties:
        image: ghcr.io/example/vector-search:1.4.0
        ports:
          - port: 8080
            expose: true
      traits:
        - type: nvidia-gpu/v1alpha1/gpu
          properties:
            products:
              - NVIDIA-A100-SXM4-80GB
              - NVIDIA-H100-80GB-HBM3
            minMemory: 40960
    - name: reindex
      type: cron-task
      properties:
        image: ghcr.io/example/vector-reindex:1.4.0
        schedule: "0 2 * * *"
      traits:
        - type: nvidia-gpu/v1alpha1/gpu
          properties:
            resource: nvidia.com/mig-1g.10gb
```
