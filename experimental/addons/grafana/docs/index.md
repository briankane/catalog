---
title: Grafana
---

The grafana addon installs [Grafana](https://grafana.com) from the Grafana community's
[chart](https://github.com/grafana-community/helm-charts/tree/main/charts/grafana). It's the Grafana the rest of the
platform finds: VelaUX links it in its menu, the prometheus addon's dashboards and data source turn up in it by
themselves, and with the [grafana-operator addon](/addons/catalog/grafana-operator/) apps ship their own dashboards
beside their workloads.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable grafana
```

This installs the `grafana` chart `15.0.0` (Grafana 13.4.0) from `https://grafana-community.github.io/helm-charts`
into `o11y-system`, on the hub, and enables the grafana-operator addon. Check it is running:

```shell
vela status addon-grafana -n vela-system
```

Then sign in, as `admin` with the password the addon generated:

```shell
kubectl -n o11y-system get secret grafana.default -o jsonpath='{.data.password}' | base64 -d; echo
kubectl -n o11y-system port-forward svc/grafana 3000
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.25 or later, the chart's floor. `chartInstall=false`
installs no Grafana: with `operator` on it still enables grafana-operator, for a Grafana you run another way.

`version` takes an exact chart version, or a range within one major, such as `~15.0.0`, from `15.0.0`. Earlier charts'
sidecars sent the admin's credentials with every dashboard they downloaded, so they're refused. The chart cuts a
major for most Grafana minors, so an upgrade to any later version is allowed; going back is refused, as Grafana
migrates its database forward only.

### The admin

The admin's username and password are in the Secret `grafana.default` in Grafana's namespace, keys `username` and
`password`. That's the name and shape the vela-prism addon reads a Grafana from, so the older o11y definitions and the
loki addon's dashboards still find it.

To choose the admin, make the Secret in `vela-system`, before or after enabling, and the addon copies it in:

```shell
kubectl -n vela-system create secret generic grafana.default --from-literal=username=admin --from-literal=password='choose-one'
```

With none, the addon generates `admin` with a random password, which is what `kubectl get secret` above reads. A
Secret of that name you made in `o11y-system` yourself is used as it is. Grafana takes the password the first time it
starts on an empty database; after that, change it in Grafana. `grafanaName` names another Secret,
`grafana.<grafanaName>`.

With `secretSource=external-secrets`, External Secrets keeps the Secret from your store instead, from the key
`adminCredentials.key`, and the addon needs the external-secrets addon 1.0.0 or later.

### Reaching it

Grafana's Service answers on port 3000, in the cluster, at `grafana.o11y-system:3000`. To reach it from outside:

| Set | What you get |
| --- | --- |
| `serviceType=LoadBalancer` | The cloud's load balancer. VelaUX's link is its address, read once it has one |
| `serviceType=NodePort` | A port on every node. VelaUX's link is a node's address and the port |
| `ingress.host` | An Ingress, and `https://` once `ingress.tlsSecret` names a certificate |
| `gateway.host`, `gateway.parentRef.name` | A Gateway API HTTPRoute on a Gateway you run |

`url` is the address people open Grafana at. It's Grafana's root URL, which the links it sends out are built from,
and VelaUX's link. Set it whenever something else is in front of Grafana; without it the addon uses the ingress or
gateway host, then the Service's outside address, then the in-cluster one.

VelaUX finds Grafana from the Config `grafana-vela` in `vela-system` (`configName`), which the addon writes with
Grafana's address and nothing else. It links a Grafana on the hub, or the one `url` names.

### What it loads

With `discovery` on, the default, Grafana loads every ConfigMap labelled `grafana_dashboard` as a dashboard and every
one labelled `grafana_datasource` as data sources, from every namespace, and picks up changes without a restart. A
dashboard goes in the folder its `grafana_folder` annotation names. Grafana's sidecars read ConfigMaps and nothing
else: the addon gives them a ClusterRole for that alone, where the chart's own would read every Secret in the cluster.

That's how the [prometheus addon](/addons/catalog/prometheus/) wires itself in: it ships its data source and its
Kubernetes dashboards as ConfigMaps, so both addons can be enabled in either order, with nothing to set.

`kubevelaDashboard` adds the KubeVela System dashboard, in the folder KubeVela: vela-core's applications, workflows
and reconciles, and cluster-gateway's requests, from the prometheus addon's Prometheus. It needs vela-core's metrics
scraped:

```shell
helm upgrade kubevela kubevela/vela-core -n vela-system --reuse-values \
  --set core.metrics.enabled=true --set core.metrics.serviceMonitor.enabled=true
```

### Definitions

The addon ships no definitions of its own. With `operator` on, the default, it enables the
[grafana-operator addon](/addons/catalog/grafana-operator/) and registers this Grafana with it, labelled
`addons.oam.dev/grafana: "true"`, which every grafana-operator definition picks by default:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: node-dashboards
  namespace: default
spec:
  components:
    - name: node-exporter-full
      type: grafana-operator/v1alpha1/dashboard
      properties:
        source:
          grafanaCom:
            id: 1860
        folder: Nodes
```

### Storage

Without `storage`, Grafana keeps its database on an `emptyDir`, so users, API keys and anything made in its UI go when
its pod restarts. Dashboards and data sources from ConfigMaps, and from grafana-operator, come back by themselves.
`storage=5Gi` gives it a volume.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later;
`installWith=argo` writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the
experimental registry, and the addon enables either dependency when it is missing. The addon waits until Flux or Argo
CD has the chart running before it reports healthy.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/grafana/parameters) page. A
parameter left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no
parameter, the hidden `values` parameter passes
[chart values](https://github.com/grafana-community/helm-charts/blob/grafana-15.0.0/charts/grafana/values.yaml) as
they are, such as `grafana.ini` settings. They override what the parameters set. Nothing checks them, so use it at
your own risk.

Already running Grafana, from a `helm install`, your own Argo CD Application or a Flux HelmRelease?
[Already running grafana?](/addons/catalog/grafana/already-running) has what the addon does with it.

Upgrading from the verified grafana addon, 0.4.4? See [Upgrading from 0.4.4](/addons/catalog/grafana/upgrading).

Applications on the o11y-definitions addon's dashboards, data sources or Configs? [Moving from
o11y-definitions](/addons/catalog/grafana/moving-from-o11y-definitions) moves each one onto grafana-operator.

## Disabling

```shell
vela addon disable grafana
```

This uninstalls Grafana, its admin Secret's copy and the VelaUX Config. grafana-operator stays, as other addons may
use it: disable it on its own. A volume from `storage` is deleted with Grafana.
