# kube-state-metrics (experimental)

Runs [kube-state-metrics](https://github.com/kubernetes/kube-state-metrics) on each cluster it targets, from the
Prometheus community's chart, for metrics on the state of the objects the Kubernetes API holds: Deployments, Pods,
Jobs and the rest. Something else scrapes them: through `prometheus.io` annotations (the default), or a ServiceMonitor
with `monitoring=true`, its job named `kube-state-metrics` as kube-prometheus-stack names it. Workloads' series carry
their Application's `app.oam.dev` labels, and the Secrets collector is off.

Where the prometheus addon runs, you don't need this one: it bundles kube-state-metrics, and both on one cluster count
every series twice. This one is for clusters with no Prometheus of their own, such as spokes shipping to a hub with an
agent.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm \
  --endpoint=https://kubevela.github.io/catalog/experimental/
# Every cluster, scraped through annotations
vela addon enable kube-state-metrics
# A ServiceMonitor instead; needs the operator's CRDs
vela addon enable kube-state-metrics monitoring=true
# Only where prometheus doesn't run
vela addon enable kube-state-metrics --clusters=spoke-eu
```

No component or trait types of its own. Its one workflow step checks the install before it starts: that nothing else
manages the release. Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. It runs in `o11y-system` under 0.3.1's
names, so `kube-state-metrics.o11y-system:8080` still answers, and `vela addon upgrade kube-state-metrics` takes 0.3.1,
whose image is gone from Docker Hub, to 1.0.0 in place. The chart has no CRDs. Disabling uninstalls it everywhere and
leaves the namespace.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/kube-state-metrics/guide.
