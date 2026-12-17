# node-exporter (experimental)

Runs the Prometheus [node exporter](https://github.com/prometheus/node_exporter) on every node of each cluster it
targets, from the Prometheus community's `prometheus-node-exporter` chart, for the nodes' own CPU, memory, disk and
network figures. Something else scrapes them: through `prometheus.io` annotations (the default), or a ServiceMonitor
with `monitoring=true`, its job named `node-exporter` as kube-prometheus-stack names it.

Where the prometheus addon runs, you don't need this one: it bundles the same exporter, and the two clash on port 9100.
The addon checks each cluster first and refuses where another DaemonSet holds the port. This one is for clusters with
no Prometheus of their own, such as spokes shipping to a hub with an agent.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm \
  --endpoint=https://kubevela.github.io/catalog/experimental/
# Every cluster, scraped through annotations
vela addon enable node-exporter
# A ServiceMonitor instead; needs the operator's CRDs
vela addon enable node-exporter monitoring=true
# Only where prometheus doesn't run
vela addon enable node-exporter --clusters=spoke-eu
```

No component or trait types of its own. It checks the install before it starts: a workflow step that nothing else
manages the release, and a short-lived Job on each cluster, removed once it passes, that port 9100 is free. Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. It runs in
`o11y-system` under 0.3.0's names, so `node-exporter.o11y-system:9100` still answers, and `vela addon upgrade
node-exporter` takes 0.3.0 to 1.0.0 in place. The chart has no CRDs. Disabling uninstalls the exporter everywhere and
leaves the namespace.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/node-exporter/guide.
