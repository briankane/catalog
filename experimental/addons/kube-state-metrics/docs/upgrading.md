## Upgrading from 0.3.1

The released kube-state-metrics addon, 0.3.1, ran kube-state-metrics itself, with no chart: a Deployment, a Service
and a ServiceAccount, all `kube-state-metrics`, in `o11y-system`, with `prometheus.io` scrape annotations. Its image,
`bitnami/kube-state-metrics:2.4.2`, is gone from Docker Hub, so a pod that restarts on a node without it cached can't
start again, and kube-state-metrics 2.4 reads APIs Kubernetes removed long before 1.33. 1.0.0 installs the
`kube-state-metrics` chart under the same names in the same namespace, so `kube-state-metrics.o11y-system:8080` keeps
answering and a Prometheus reading the annotations keeps scraping it:

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon upgrade kube-state-metrics
```

In VelaUX, choose **Upgrade** on the addon. Nothing needs switching on: the chart can't install over 0.3.1's objects,
and kube-state-metrics holds no data, so the upgrade deletes 0.3.1's and installs the chart's in their place on each
cluster. No metrics are collected for the few seconds that takes. It first checks that the Deployment, Service and
ServiceAccount `kube-state-metrics` there are 0.3.1's, and stops, naming them, if any is someone else's.
[What an upgrade runs](/addons/catalog/kube-state-metrics/upgrading#what-an-upgrade-runs) lists each step.

### What changes

| 0.3.1 | In 1.0.0 |
| --- | --- |
| `bitnami/kube-state-metrics:2.4.2` | The chart's pinned kube-state-metrics, 2.21.0, from `registry.k8s.io`. Bitnami's images in `image`, `bitnamilegacy` included, are ignored, as their tags aren't the chart's; another mirror keeps its registry and repository, and its tag is ignored. Set `imageRegistry` from now on |
| `app.oam.dev/name` and `app.oam.dev/namespace` on Deployments' `kube_deployment_labels` | The same two, plus `app.oam.dev/component`, on Deployments, StatefulSets, DaemonSets, Jobs, CronJobs and Pods (`applicationLabels`). The grafana addon's dashboards that filter on them keep working |
| Metrics on Secrets, and a ClusterRole that could list and watch every Secret | Off (`secretMetrics`), and no Secrets rule in the ClusterRole |
| ClusterRole `o11y-system:kube-state-metrics` | ClusterRole `kube-state-metrics`, from the chart; 0.3.1's goes once the upgrade finishes |
| `cpu` (0.1) and `memory` (250Mi) as request and limit | Requests of 10m and 64Mi and no limits, unless the upgrade carries 0.3.1's `cpu` and `memory`, which still set both. Set `resources` instead; giving both is refused |
| The scrape annotations | Kept with `monitoring=false`, the default, now with the port and path |

The `o11y-system` namespace is released rather than deleted, as grafana and loki may share it.

The steps run as Jobs of `ghcr.io/kubevela/addon-migrate` on each cluster. Where clusters can't pull from ghcr.io, point
`migration.image` at a mirror's copy. `migration.clear-0x=false` skips the clear, for when you've removed 0.3.1's
objects yourself.

### When it stops

A refusal shows in `vela status` only as the step not being healthy. The reason is in the Job's log:

```shell
vela status addon-kube-state-metrics -n vela-system
kubectl -n vela-system logs -l app.oam.dev/name=addon-kube-state-metrics,batch.kubernetes.io/job-name --tail=3 --prefix
```

On a spoke the Job runs there, so read its log with that cluster's kubeconfig. The Job keeps retrying, so once what it
named is moved or deleted, the upgrade carries on by itself.
