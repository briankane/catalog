Experimental, as Dynamic Resource Allocation is in the GPU Operator. Needs the addon's `allocation` set to `dra`, which installs with Flux or Argo CD.

The trait asks for GPUs through Dynamic Resource Allocation rather than a resource limit: a claim for `count` GPUs of
the `gpu.nvidia.com` device class, which the scheduler allocates as it places each pod. With `share` off, each pod
gets its own claim from a ResourceClaimTemplate named `<component>-gpu`; with it on, every pod uses one ResourceClaim
of that name, the same GPUs for all of them. The container (the one named as the component, or `container`) is wired
to the claim through `resources.claims`.

`products` and `minMemory` become CEL selectors on what the NVIDIA DRA driver reports for each GPU: `productName`,
which keeps its spaces (`NVIDIA H100 80GB HBM3`, where the `gpu` trait's node labels have hyphens), and `memory`.

A template is ready as soon as it exists. A shared claim reports unhealthy until the scheduler allocates it, which it
does with the first pod it places, and then names the GPUs. Kueue's DRA support is alpha: this trait isn't checked
with it.

## Example

A batch job whose every pod takes one H100:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: llm-batch
  namespace: default
spec:
  components:
    - name: llm-batch
      type: task
      properties:
        image: ghcr.io/example/llm-batch:0.9.0
        count: 4
      traits:
        - type: nvidia-gpu/v1alpha1/gpu-claim
          properties:
            products:
              - NVIDIA H100 80GB HBM3
```
