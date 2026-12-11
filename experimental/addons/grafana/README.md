# Grafana (experimental)

Installs [Grafana](https://grafana.com) from the Grafana community's chart into `o11y-system`, on the hub, answering
on `grafana.o11y-system:3000` as the verified grafana addon's did. It links itself in VelaUX's menu, and loads the
dashboards and data sources other addons ship as ConfigMaps, the prometheus addon's among them.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable grafana                            # Grafana 13.4.0, chart 15.0.0
vela addon enable grafana serviceType=LoadBalancer   # VelaUX links the LoadBalancer's address
```

The admin is the Secret `grafana.default`: made by you in `vela-system` and copied in, or generated with a random
password. No password passes through the addon's parameters.

With `operator` on, the default, it enables the grafana-operator addon and registers this Grafana with it, so apps
ship their own dashboards, data sources and folders as `grafana-operator/v1alpha1/*` components.

The verified grafana addon, 0.4.4, is untouched. Enabling this one over it upgrades in place, with
`migration.enabled=true`: see `docs/upgrading.md`.

Needs KubeVela 1.12 or later and Kubernetes 1.25 or later. `version` is an exact chart version, or a range within one
major, from 15.0.0.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/grafana/guide.
