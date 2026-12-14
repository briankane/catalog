Ray Serve applications on a Ray cluster of their own. When the cluster's settings change, KubeRay starts a new cluster,
waits until it serves, moves traffic over and deletes the old one, so a change to the image or the workers drops no
requests; a change to an application alone is applied in place. `upgrade: Incremental` moves traffic over in steps
through a Gateway instead, and `None` changes the cluster in place.

Serve answers on the `<component>-serve-svc` Service, port 8000, at each application's `routePrefix`. The component is
healthy while Serve has endpoints up; its message counts them and says when an upgrade is rolling, and when an
application fails to deploy it names it, with Ray's message.

A volume's `newClaim` makes the PersistentVolumeClaim it mounts, deleted with the component; `claim` mounts one that is
already there, such as the one a `kuberay/v1alpha1/ray-job` leaves a model on. See
[Volumes](/addons/catalog/kuberay/guide#volumes).

## Example

A model served by two replicas on GPU workers, with its arguments and packages.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: llm
  namespace: serve
spec:
  components:
    - name: llm
      type: kuberay/v1alpha1/ray-service
      properties:
        image: rayproject/ray:2.61.0-gpu
        applications:
          - name: llm
            importPath: serve_app:app
            routePrefix: /v1
            args:
              model: Qwen/Qwen2.5-0.5B
            deployments:
              - name: LLM
                num_replicas: 2
                ray_actor_options:
                  num_gpus: 1
            runtimeEnv:
              workingDir: https://github.com/example/serve/archive/main.zip
              pip: ["vllm"]
        cluster:
          workerGroups:
            - name: gpu
              replicas: 2
              cpu: "4"
              memory: 16Gi
              gpu: 1
```
