---
title: grafana-operator
---

The grafana-operator addon installs [grafana-operator](https://grafana.github.io/grafana-operator/), which keeps
Grafana dashboards, data sources and folders as Kubernetes objects and puts them into one Grafana or many. An app
ships its own beside its workloads, as components, and they come back by themselves if anyone deletes them in
Grafana's UI.

The addon's definitions are the `v1alpha1` API line of the `grafana-operator` crate, so an Application names each one
in full, as `grafana-operator/v1alpha1/dashboard`; the installed definition is `grafana-operator-v1alpha1-dashboard`.
See [Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each
has its own reference page, linked from the [addon's overview](/addons/catalog/grafana-operator/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable grafana-operator
```

This installs the `grafana-operator` chart `5.26.0` from `https://grafana.github.io/helm-charts` into
`grafana-operator`, on the hub. It watches every namespace. Check it is running:

```shell
vela status addon-grafana-operator -n vela-system
```

Usually you won't enable it yourself: the [grafana addon](/addons/catalog/grafana/) enables it, unless its `operator`
is off, and registers its own Grafana with it.

The addon needs KubeVela 1.12 or later, and Kubernetes 1.25 or later. `chartInstall=false` installs the definitions
alone, for a cluster that already runs grafana-operator some other way.

`version` takes an exact chart version, or a range within major 5, such as `~5.26.0`, from `5.21.1`. Going back is
refused, as older CRDs would drop fields the dashboards and data sources in the cluster use.

### CRDs

The chart's CRDs come from its templates rather than its `crds/` folder (`crds.immutable: false`), so they upgrade
with the chart. Helm's keep policy leaves them when the addon is disabled, on every installer, with every dashboard,
data source and folder in them.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later;
`installWith=argo` writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the
experimental registry, and the addon enables either dependency when it is missing. The addon waits until Flux or Argo
CD has the chart running before it reports healthy.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/grafana-operator/parameters) page.
A parameter left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no
parameter, the hidden `values` parameter passes
[chart values](https://github.com/grafana/grafana-operator/blob/v5.26.0/deploy/helm/grafana-operator/values.yaml) as
they are. They override what the parameters set. Nothing checks them, so use it at your own risk.

`resyncPeriod` is how often the operator puts each dashboard, data source and folder back as written, undoing edits
made in Grafana's UI. Each definition can set its own.

`monitoring` adds a ServiceMonitor for the operator, and its dashboard as a ConfigMap the grafana addon's Grafana loads.

Already running grafana-operator, from a `helm install`, your own Argo CD Application or a Flux HelmRelease?
[Already running grafana-operator?](/addons/catalog/grafana-operator/already-running) has what the addon does with it.

## Which Grafana

Every definition picks its Grafana by labels, in `instanceSelector`. The default is `addons.oam.dev/grafana: "true"`,
the label the grafana addon puts on the Grafana it registers. So with the grafana addon enabled, a dashboard needs
nothing more:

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

For any other Grafana, register it with an [`instance`](/addons/catalog/grafana-operator/definitions/grafana-operator-v1alpha1-instance),
labelled your own way, and name those labels in each definition's `instanceSelector`. A definition's selector is fixed
once it is made: to move it to another Grafana, delete the component and make it again.

A component that matches no Grafana turns unhealthy, saying which labels it looked for.

## Credentials

A `datasource` never takes a password's value. Each secure setting names a Secret key, and grafana-operator reads it
when it sends the data source to Grafana, so the value isn't in the Application, its revisions or KubeVela's
ResourceTracker.

## Disabling

```shell
vela addon disable grafana-operator
```

This uninstalls the operator. Its CRDs stay, with every dashboard, data source and folder in them, but nothing keeps
them in Grafana until an operator is back. What the operator put in Grafana stays there.
