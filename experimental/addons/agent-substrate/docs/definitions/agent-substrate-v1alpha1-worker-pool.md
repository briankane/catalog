A worker pool is a set of worker pods in one namespace, each running many agent sandboxes of a single class. Agents
and harnesses in the namespace run their sandboxes on it, by name. kagent on line 1.x makes `kagent-default` in its own
namespace; make another pool wherever agents run elsewhere, or for another class.

| Class | Runs on | Sandbox config |
| --- | --- | --- |
| `gvisor` (default) | any Linux node, with nothing installed | `gvisor-default`, which the addon's chart ships |
| `microvm` | nodes with `/dev/kvm` | one you write with [`agent-substrate/v1alpha1/sandbox-config`](/addons/catalog/agent-substrate/definitions/agent-substrate-v1alpha1-sandbox-config) |

The class can't change once the pool exists: make a second pool for the other one. The worker image defaults to the
class's image at Agent Substrate 1.0.1, the version this line ships with; set `workerImage` for a mirror or a later
patch.

Workers hold `SYS_ADMIN` and `NET_ADMIN` to run their sandboxes, so the namespace needs Pod Security `privileged`.
Kubernetes enforces nothing by default; label the namespace if your cluster does:

```shell
kubectl label namespace team-a pod-security.kubernetes.io/enforce=privileged
```

A pool is healthy once Agent Substrate's controller has resolved its sandbox class to a config and every worker is
ready. Until then its status says which: `sandbox class microvm is not resolved: SandboxConfigNotFound`, or
`1/2 gvisor workers ready`.

## Examples

A gVisor pool of two workers for team A's agents, on nodes kept for sandboxes:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: agent-workers
  namespace: team-a
spec:
  components:
    - name: workers
      type: agent-substrate/v1alpha1/worker-pool
      properties:
        replicas: 2
        resources:
          requests:
            cpu: "2"
            memory: 4Gi
        nodeSelector:
          workload: sandboxes
        tolerations:
          - key: ate.dev/sandboxClass
            operator: Exists
            effect: NoSchedule
```
