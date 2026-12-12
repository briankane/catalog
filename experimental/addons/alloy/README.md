# alloy (experimental)

Installs [Grafana Alloy](https://grafana.com/oss/alloy-opentelemetry-collector/) on every node as the platform's
telemetry agent, from Grafana's `alloy` chart: pod logs and Kubernetes events to Loki, OTLP traces to Tempo or Jaeger,
pprof profiles to Pyroscope, and metrics remote-written to a central Prometheus. App teams opt their pods in with a
trait; they never write a pipeline or name a sink.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable alloy                          # every pod's logs to the loki addon
vela addon enable alloy logs.collect=selected    # only the components with the pod-logs trait
```

| Definition | Type | What it is |
| --- | --- | --- |
| `alloy/v1alpha1/pod-logs` | Trait | Sends a component's logs to Loki, with `logs.collect=selected` |
| `alloy/v1alpha1/otlp` | Trait | Points a component's OpenTelemetry SDK at the Alloy on its node, with `traces` |
| `alloy/v1alpha1/profiles` | Trait | Has Alloy pull a component's pprof profiles into Pyroscope, with `profiles` |

One log tailer per cluster: beside the vector addon, enable it with `logs.collect=off`.

Needs KubeVela 1.12 or later and Kubernetes 1.25 or later. See [docs/index.md](docs/index.md).
