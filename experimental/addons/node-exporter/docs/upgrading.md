## Upgrading from 0.3.0

The released node-exporter addon, 0.3.0, ran node_exporter itself, with no chart: a DaemonSet on the pod network and a
Service, both `node-exporter`, in `o11y-system`, with `prometheus.io` scrape annotations. 1.0.0 installs the
`prometheus-node-exporter` chart under the same names in the same namespace, so `node-exporter.o11y-system:9100` keeps
answering and a Prometheus reading the annotations keeps scraping it:

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon upgrade node-exporter
```

In VelaUX, choose **Upgrade** on the addon. Nothing needs switching on: the chart can't install over 0.3.0's DaemonSet
and Service, and an exporter holds no data, so the upgrade deletes 0.3.0's and installs the chart's in their place on
each cluster. No figures are collected for the few seconds that takes. It first checks that the DaemonSet and Service
`node-exporter` there are 0.3.0's, and stops, naming them, if either is someone else's.
[What an upgrade runs](/addons/catalog/node-exporter/upgrading#what-an-upgrade-runs) lists each step.

### What changes

| 0.3.0 | In 1.0.0 |
| --- | --- |
| The pod network | The node's own network, as upstream runs it, so the network figures are the node's interfaces. Port 9100 is now taken on every node: the [port check](/addons/catalog/node-exporter/guide#with-the-prometheus-addon) doesn't run on this upgrade, nor on a parameter change before the next one, so turn off any other node exporter on the host network first, such as the prometheus addon's `nodeExporter` |
| `quay.io/prometheus/node-exporter` with no tag, so `latest` | The chart's pinned node_exporter, 1.13.1, distroless. A mirror in `image` keeps its registry and repository; its tag is ignored. Set `imageRegistry` from now on |
| `cpu` (0.1) and `memory` (250Mi) as request and limit | Requests of 10m and 32Mi and a 64Mi limit, unless the upgrade carries 0.3.0's `cpu` and `memory`, which still set both. Set `resources` instead; giving both is refused |
| No tolerations | Every taint, so control-plane nodes are measured too |
| The scrape annotations | Kept with `monitoring=false`, the default, now with the port and path |

The `o11y-system` namespace is released rather than deleted, as grafana and loki may share it.

The steps run as Jobs of `ghcr.io/kubevela/addon-migrate` on each cluster. Where clusters can't pull from ghcr.io, point
`migration.image` at a mirror's copy. `migration.clear-0x=false` skips the clear, for when you've removed 0.3.0's
objects yourself.

### When it stops

A refusal shows in `vela status` only as the step not being healthy. The reason is in the Job's log:

```shell
vela status addon-node-exporter -n vela-system
kubectl -n vela-system logs -l app.oam.dev/name=addon-node-exporter,batch.kubernetes.io/job-name --tail=3 --prefix
```

On a spoke the Job runs there, so read its log with that cluster's kubeconfig. The Job keeps retrying, so once what it named is moved or deleted, the upgrade carries on by itself.
