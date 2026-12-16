# agent-substrate

[Agent Substrate](https://github.com/agent-substrate/substrate) runs AI agents in sandboxes: each agent's code runs
under gVisor or in a microVM, many to a worker pod, snapshotted while idle and woken on its next request, with an
identity of its own and its credentials added on the way out rather than held. It's what kagent 1.x runs its agents on.
This addon installs it with its Helm charts and gives platform teams two definitions:

| Definition | Type | What it does |
| --- | --- | --- |
| `agent-substrate/v1alpha1/worker-pool` | component | A pool of worker pods in a namespace, running agent sandboxes of one class |
| `agent-substrate/v1alpha1/sandbox-config` | component | The runtime assets of a sandbox class, in versions |

Needs KubeVela 1.12 or later, and Kubernetes 1.35 or later with pod certificates: served with no flags from 1.37, and
on 1.35 and 1.36 turned on by hand. The addon's preflight checks, and names what is missing.

## Enable

Prepare a PostgreSQL database and put its two connection strings in Secrets in `ate-system` (the docs give the setup),
then:

```shell
vela addon enable agent-substrate
```

This installs the `substrate-crds`, `substrate-podcert`, `substrate-atelet` and `substrate` charts at 1.0.1 from
`oci://ghcr.io/kagent-dev/substrate/helm` into `ate-system`, on the hub. A bootstrap Job makes the CA pools and keys
the charts read, each only once, and never through the addon's Application. Snapshots go to a bundled RustFS by
default, for trying it; use `objectStore=s3` or `objectStore=gcs` for anything else:

```shell
vela addon enable agent-substrate objectStore=s3 s3.bucket=agent-snapshots s3.region=eu-west-1
```

Then kagent on Agent Substrate:

```shell
vela addon enable kagent line=1.x
```

## Use

A pool of gVisor workers for a team's agents:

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
```

See the [addon's docs](https://kubevela.io/addons/catalog/agent-substrate/) for the database setup, the flags for
Kubernetes 1.35 and 1.36, who may call Agent Substrate, and what disabling it leaves behind.
