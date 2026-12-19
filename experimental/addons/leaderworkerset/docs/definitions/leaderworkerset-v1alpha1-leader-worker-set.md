The component makes a LeaderWorkerSet: `replicas` groups of `size` pods each, a leader and its workers, which
LeaderWorkerSet starts, scales, updates and replaces as one unit. It suits a model too big for one node, served by an
inference engine across several (vLLM with Ray, SGLang), and any job whose pods only work together.

Every pod gets `LWS_LEADER_ADDRESS` (the leader's DNS name), `LWS_GROUP_SIZE` and `LWS_WORKER_INDEX` (0 for the
leader), so the engine finds its group without a discovery service. The leader runs the workers' container unless
`leader` says what differs; a field `leader` leaves out comes from the workers' own.

With `restartPolicy` at its default, `RecreateGroupOnPodRestart`, a pod that fails or is deleted takes its whole group
with it, and LeaderWorkerSet makes the group again: a half-group can't serve, so it never stays up as one. `None`
restarts the pod alone. `maxGroupRestarts` caps the recreations, after which LeaderWorkerSet keeps the failed pods for a
look until the leader pod is annotated `leaderworkerset.sigs.k8s.io/recover=true`.

`service` puts a Service named for the component in front of the leaders, so a client reaches a group through its
leader (`<component>.<namespace>.svc`), which the details name. `gpus` sets `nvidia.com/gpu` limits on every pod and
`sharedMemory` mounts `/dev/shm` as memory, which most multi-node engines need.

The component is healthy once LeaderWorkerSet has seen its latest change and every group is ready. Its message says how
many groups are ready, or why not, from LeaderWorkerSet's own conditions.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: llama-405b
  namespace: ml-team
spec:
  components:
    - name: llama
      type: leaderworkerset/v1alpha1/leader-worker-set
      properties:
        replicas: 2
        size: 2
        image: vllm/vllm-openai:v0.34.0
        gpus: 8
        sharedMemory: 15Gi
        startupPolicy: LeaderReady
        env:
          - name: HF_TOKEN
            secret:
              name: hf-token
              key: HF_TOKEN
        leader:
          command: ["sh", "-c"]
          args:
            - ray start --head --port=6379 && vllm serve meta-llama/Llama-3.1-405B-Instruct --tensor-parallel-size 8 --pipeline-parallel-size 2
        command: ["sh", "-c"]
        args:
          - ray start --address=$(LWS_LEADER_ADDRESS):6379 --block
        ports:
          - port: 8000
            name: http
        service:
          port: 8000
```
