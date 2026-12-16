# Fluent Bit

Installs [Fluent Bit](https://fluentbit.io) on every node through the [Fluent Operator](https://github.com/fluent/fluent-operator),
so every pod's logs are collected and sent to the platform's outputs, and lets each team send its own namespace's logs
to sinks of its own, parsed and trimmed on the way. The operator's chart installs with the built-in `helmchart`
component on every cluster, or the ones `clusters` names, or through Flux or Argo CD. Fluentd is left out.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable fluent-bit 'outputs[0].name=loki' 'outputs[0].type=loki' 'outputs[0].host=loki.o11y-system.svc'
```

| Definition | Type | What it is |
| --- | --- | --- |
| `fluent-bit/v1alpha1/pipeline` | Component | Sends the namespace's logs to sinks of the team's own, with credentials from Secrets in the namespace, and drops or throttles them before every output |
| `fluent-bit/v1alpha1/logs` | Trait | Picks a parser for a component's logs, drops its lines by level or path, or keeps them out altogether |

The definitions are the `v1alpha1` API line of the `fluent-bit` crate, so an Application names them in full, as
`type: fluent-bit/v1alpha1/pipeline`; a bare `pipeline` is refused.

Every namespaced Fluent Bit object, whoever writes it, is held by an admission policy to the shapes the definitions
write, so a team reads only its own namespace's logs. One log tailer per cluster: the addon refuses to enable beside
the vector or alloy addon while either tails pod logs.

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. Everything installs into the `fluent` namespace, which is
fixed.

## Tests

```shell
vela def test experimental/addons/fluent-bit
experimental/addons/fluent-bit/tests/vap/test.sh --mutate
```

The second runs the admission policy against a local API server, from envtest's binaries, with the cases under
`tests/vap/`: every shape it refuses, and every object the definitions write.
