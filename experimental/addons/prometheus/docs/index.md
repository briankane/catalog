---
title: Prometheus
---

The prometheus addon installs [Prometheus](https://prometheus.io) through the Prometheus operator, from the
community's [kube-prometheus-stack](https://github.com/prometheus-community/helm-charts/tree/main/charts/kube-prometheus-stack)
chart: Prometheus, Alertmanager, node-exporter, kube-state-metrics and the chart's rules and alerts for Kubernetes.
Apps don't write Prometheus configuration. Each one says what to scrape, and what to alert on, beside itself, and the
operator gathers it all up.

The addon's definitions are the `v1alpha1` API line of the `prometheus` crate, so an Application names each one in
full, as `prometheus/v1alpha1/service-monitor`; the installed definition is `prometheus-v1alpha1-service-monitor`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/prometheus/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable prometheus
```

This installs kube-prometheus-stack `96.0.0` from `https://prometheus-community.github.io/helm-charts` into
`monitoring`, on every cluster, or the ones `clusters` names, so each cluster runs a Prometheus of its own. Check it
is running:

```shell
vela status addon-prometheus -n vela-system
```

Then look at it:

```shell
kubectl -n monitoring port-forward svc/prometheus-prometheus 9090
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.25 or later, the chart's floor. `chartInstall=false`
installs the definitions alone, for a cluster that already runs the Prometheus operator some other way.

`version` takes an exact chart version, `88.0.0` or later. A range is refused, since the CRDs come from one release.
The chart moves major most weeks, mostly for its CRDs and subcharts, so an upgrade to any later version is allowed;
going back is refused, as the older CRDs would drop fields the monitors and rules in the cluster use.

### CRDs

The Prometheus operator's ten CRDs come to 4.5 MiB, past what Helm can keep in a release, and Helm never upgrades a
chart's CRDs anyway. So the chart installs without them, and a Job ahead of it applies them from the chart's release
tag on GitHub, with server-side apply, on every install and upgrade. Each cluster needs to reach
`raw.githubusercontent.com`, or a mirror with the same layout named in `crdsURL`.

Disabling the addon leaves the CRDs, on every installer, so every ServiceMonitor, PodMonitor, rule and Alertmanager
config stays in place, with nothing reading them until a Prometheus is back.

### What it picks up

The chart's Prometheus, as shipped, only picks up monitors and rules labelled for its own Helm release. The addon
turns that off: Prometheus picks up every ServiceMonitor, PodMonitor, Probe, ScrapeConfig and PrometheusRule, in
every namespace. That's what other addons' `monitoring` parameters expect (cert-manager's, kro's, Gitea's and the
rest make a ServiceMonitor beside the tool, with no label for any particular Prometheus), and what the definitions
below make.

To share a cluster between Prometheuses, `monitorLabels` narrows it to the ones carrying those labels. Each
definition takes the same labels in its own `monitorLabels`.

Alertmanager picks up every AlertmanagerConfig too. Each only routes alerts labelled with its own namespace, so a
team's config can't swallow another team's alerts.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later; `installWith=argo`
writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the experimental registry, and
the addon enables either dependency when it is missing; an older one already enabled is refused. The addon waits until
Flux or Argo CD has the chart running before it reports healthy.

```shell
vela addon enable prometheus installWith=flux
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/prometheus/parameters) page. A
parameter left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no
parameter, the hidden `values` parameter passes
[chart values](https://github.com/prometheus-community/helm-charts/blob/kube-prometheus-stack-96.0.0/charts/kube-prometheus-stack/values.yaml)
as they are. They override what the parameters set. Nothing checks them, so use it at your own risk.

Prometheus keeps 10 days of samples by default. Without `storage` it keeps them in an `emptyDir`, which a restart
empties: for anything you'd miss, give it a volume, sized with `retentionSize` in mind. `replicas` runs more than
one Prometheus, each scraping everything; `highAvailability` adds PodDisruptionBudgets and a second Alertmanager,
and needs `replicas` of 2 or more.

`controlPlane` scrapes etcd, the scheduler, the controller manager and kube-proxy. On EKS, GKE and AKS the provider
keeps those out of reach, and k3s runs them in one process, so turn it off there, or their down alerts fire for good.

Grafana is off by default. `grafana=true` runs the chart's, with its Kubernetes dashboards and this Prometheus as
its data source, and Alertmanager as another while `alertmanager` is on. Either way, the addon ships those data sources
and dashboards as labelled ConfigMaps, so the [grafana addon](/addons/catalog/grafana/), enabled beside it, shows them
with nothing to set up.

Already running kube-prometheus-stack, from a `helm install`, your own Argo CD Application or a Flux HelmRelease?
[Already running prometheus?](/addons/catalog/prometheus/already-running) has what the addon does with it, what it
refuses, and how to hand it over.

## Scraping an app

An app with a `/metrics` endpoint gets scraped with one trait. This is the Prometheus project's example app, which
counts its requests in `http_requests_total`, as a `webservice` with a
[`service-monitor`](/addons/catalog/prometheus/definitions/prometheus-v1alpha1-service-monitor), and an alert for
when it starts failing:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: default
spec:
  components:
    - name: orders
      type: webservice
      properties:
        image: quay.io/brancz/prometheus-example-app:v0.5.0
        ports:
          - port: 8080
            expose: true
      traits:
        - type: prometheus/v1alpha1/service-monitor
          properties:
            port: port-8080
            interval: 15s
    - name: orders-alerts
      type: prometheus/v1alpha1/alert-rules
      properties:
        alerts:
          - name: OrdersFailing
            expr: sum(rate(http_requests_total{job="orders",code=~"5.."}[5m])) > 0
            for: 5m
            severity: critical
            summary: orders is returning errors
```

A `webservice` names each port `port-<number>`, so the trait scrapes `port-8080`. The trait's status says which
Prometheus took the ServiceMonitor, and the alert rules' status says which loaded them. A Prometheus that refuses
one, over a query it can't parse or a timeout longer than the interval, turns it unhealthy with the reason:

```shell
vela status shop
```

The crate's definitions:

| Definition | Type | What it is |
| --- | --- | --- |
| [`service-monitor`](/addons/catalog/prometheus/definitions/prometheus-v1alpha1-service-monitor) | Trait | Scrapes the component's Service, on a named port |
| [`pod-monitor`](/addons/catalog/prometheus/definitions/prometheus-v1alpha1-pod-monitor) | Trait | Scrapes the component's pods directly, with no Service |
| [`alert-rules`](/addons/catalog/prometheus/definitions/prometheus-v1alpha1-alert-rules) | Component | Alerts, and recording rules that keep a query's result as a series |
| [`scrape-config`](/addons/catalog/prometheus/definitions/prometheus-v1alpha1-scrape-config) | Component | Scrapes targets outside the cluster, by address |
| [`alertmanager-config`](/addons/catalog/prometheus/definitions/prometheus-v1alpha1-alertmanager-config) | Component | Sends the namespace's alerts to Slack, a webhook, PagerDuty or email |
| [`endpoint`](/addons/catalog/prometheus/definitions/prometheus-v1alpha1-endpoint) | Source | The in-cluster URL of Prometheus or Alertmanager, for an app, a scaler or a dashboard to query |

The health the definitions report comes from the operator's `StatusForConfigurationResources` feature, which the
addon turns on. On an operator without it (with `chartInstall=false`), each is healthy once applied, and its status
says no Prometheus reports selecting it.

## Thanos

With the [thanos addon](/addons/catalog/thanos/guide) on the hub, `thanos` sends every cluster's Prometheus to
Thanos, so the fleet can be queried as one and its history kept in a bucket. Each Prometheus carries its cluster's
name as the `cluster` external label: `local` on the hub, and the name each spoke was joined with. A workflow step
writes the name into the `prometheus-cluster` ConfigMap on each cluster once Prometheus is there, and Prometheus reads
it from its environment. Thanos needs it to tell the clusters apart, so leave it as it is.

Two ways in, one at a time:

| `thanos` | What runs on each cluster |
| --- | --- |
| `receive` | Prometheus sends every sample to the hub's Thanos Receive by remote write, with a client certificate |
| `objectStorage` | A sidecar uploads each two-hour block to the bucket, and serves the hub's Query its last two hours |

```shell
vela addon enable prometheus \
  thanos.receive.url=https://thanos-receive.example.com:10908/api/v1/receive \
  thanos.receive.tls.secret=thanos-receive-client
```

`thanos.receive.tls.secret` names a `kubernetes.io/tls` Secret in the addon's namespace on every cluster, holding the
cluster's certificate, its key and the CA's `ca.crt`; the thanos addon's guide shows how to make them. With
`thanos.objectStorage`, the bucket's key Secret must be in that namespace on every cluster too. Either way, no key
passes through the addon. Setting both is refused; to move from one to the other, disable the addon and enable it
again, since an upgrade keeps what was set before.

## Credentials

No definition takes a credential's value. A scrape target's password or token, a Slack webhook URL, a PagerDuty key
or an SMTP password is read from a Secret in the Application's namespace, which the definition names, and the
operator reads when it builds the configuration. That keeps them out of the Application and out of what KubeVela
records about the objects it applies, and lets a Secret rotate without touching the Application. Enabling the addon
waits on no credential.

## Beside the older addons

The catalog's `prometheus-server`, `node-exporter`, `kube-state-metrics` and `o11y-definitions` addons are untouched,
and can run beside this one: `prometheus-server` installs into `o11y-system` and scrapes by annotation, which this
Prometheus doesn't read. With this addon running, the older `node-exporter` and `kube-state-metrics` are redundant;
disable them once nothing reads their metrics. The older `prometheus-scrape` trait's annotations aren't read here
either: give those components a `service-monitor` instead.

## Disabling

```shell
vela addon disable prometheus
```

Disabling uninstalls Prometheus, Alertmanager and the exporters, and with them every sample Prometheus kept, unless it
had `storage`. It leaves, on every installer:

- The operator's CRDs, and every ServiceMonitor, PodMonitor, rule and Alertmanager config in them. To remove them,
  and everything in them, once nothing uses them:

  ```shell
  kubectl get crd -o name | grep monitoring.coreos.com | xargs kubectl delete
  ```

- Prometheus's volumes, with `storage`, which Kubernetes keeps when a StatefulSet goes. A later install with the same
  namespace picks them up again. To let them go:

  ```shell
  kubectl -n monitoring delete pvc -l operator.prometheus.io/name=prometheus
  ```

- The namespace. Once nothing else of yours is in it, on each cluster the addon ran on:

  ```shell
  kubectl delete namespace monitoring
  ```
