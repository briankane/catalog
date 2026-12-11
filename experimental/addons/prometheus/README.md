# Prometheus (experimental)

Installs [Prometheus](https://prometheus.io) through the Prometheus operator, from the community's
kube-prometheus-stack chart: Prometheus, Alertmanager, node-exporter, kube-state-metrics and the chart's rules for
Kubernetes, into `monitoring`, on every cluster, or the ones `clusters` names.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable prometheus                    # kube-prometheus-stack 96.0.0
vela addon enable prometheus installWith=flux   # through a Flux HelmRelease; needs the fluxcd addon 4.0.0 or later
```

Prometheus picks up every ServiceMonitor, PodMonitor, Probe, ScrapeConfig and PrometheusRule in every namespace,
which is what other addons' `monitoring` parameters expect; `monitorLabels` narrows it.

| Definition | Type | What it is |
| --- | --- | --- |
| `prometheus/v1alpha1/service-monitor` | Trait | Scrapes the component's Service, on a named port |
| `prometheus/v1alpha1/pod-monitor` | Trait | Scrapes the component's pods directly, with no Service |
| `prometheus/v1alpha1/alert-rules` | Component | Alerts, and recording rules |
| `prometheus/v1alpha1/scrape-config` | Component | Scrapes targets outside the cluster, by address |
| `prometheus/v1alpha1/alertmanager-config` | Component | Sends the namespace's alerts to Slack, a webhook, PagerDuty or email |
| `prometheus/v1alpha1/endpoint` | Source | The in-cluster URL of Prometheus or Alertmanager |

No definition takes a credential's value: passwords, tokens, webhook URLs and keys are read from a Secret the
definition names.

The older `prometheus-server`, `node-exporter`, `kube-state-metrics` and `o11y-definitions` addons are untouched and
can run beside it.

Needs KubeVela 1.12 or later and Kubernetes 1.25 or later. `version` is an exact chart version from 88.0.0. The
operator's CRDs come from the chart's release tag through a Job and upgrade with it; disabling leaves them, with every
monitor and rule in them.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/prometheus/guide.
