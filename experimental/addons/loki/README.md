# loki

Installs [Grafana Loki](https://grafana.com/oss/loki/) 3.7 from the Grafana community's `loki` chart, as one process on
the hub, with retention per namespace, a data source for the grafana addon, LogQL alert rules, and object storage by
Secret reference. Logs are sent by the vector addon's agents.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable loki
```

Needs KubeVela 1.12 or later and Kubernetes 1.25 or later. Upgrading from the verified 0.3.2 needs
`migration.enabled=true`: see `docs/upgrading.md`.

The full guide is in [docs/index.md](docs/index.md), and on [kubevela.io](https://kubevela.io/addons/catalog/loki/).
