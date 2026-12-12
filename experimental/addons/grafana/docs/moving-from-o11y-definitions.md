---
title: Moving from o11y-definitions
---

## Moving from o11y-definitions

The o11y-definitions addon is the set of definitions the 0.x observability addons were built on: grafana 0.4.4,
loki 0.3.2 and prometheus-server 0.3.3. Each of its definitions writes a dashboard, a data source or a Grafana through
the vela-prism addon's API, which pushes it into Grafana. It gets no new release. It stays in the verified registry as
it is, and an Application using it keeps working, beside grafana 1.0.0 too, for as long as vela-prism and
o11y-definitions are enabled: grafana 1.0.0 keeps its admin Secret where vela-prism reads it.

So there's no rush. This page moves each use, one Application at a time, onto the
[grafana-operator addon](/addons/catalog/grafana-operator/)'s definitions, which this addon enables, and onto the data
sources the [prometheus](/addons/catalog/prometheus/) and [loki](/addons/catalog/loki/) addons ship themselves.

| o11y-definitions | Kind | Moves to |
| --- | --- | --- |
| [`grafana-dashboard`](#grafana-dashboard-component) | Component | A [`dashboard`](/addons/catalog/grafana-operator/definitions/grafana-operator-v1alpha1-dashboard) component |
| [`grafana-dashboard`](#grafana-dashboard-trait) | Trait | A `dashboard` component in the same Application |
| [`import-grafana-dashboard`](#import-grafana-dashboard) | Workflow step | A `dashboard` component, from `source.url` or `source.grafanaCom` |
| [`grafana-datasource`](#grafana-datasource) | Component | A [`datasource`](/addons/catalog/grafana-operator/definitions/grafana-operator-v1alpha1-datasource) component |
| [`install-datasource-from-addon`](#install-datasource-from-addon-and-install-datasource-from-config) | Workflow step | Nothing: the prometheus addon ships its data source |
| [`install-datasource-from-config`](#install-datasource-from-addon-and-install-datasource-from-config) | Workflow step | Nothing: the prometheus and loki addons ship theirs |
| [`install-kubernetes-api-datasource`](#install-kubernetes-api-datasource) | Workflow step | Nothing, on purpose |
| [`grafana-access`](#grafana-access) | Component | Nothing for this addon's Grafana; an [`instance`](/addons/catalog/grafana-operator/definitions/grafana-operator-v1alpha1-instance) component for another |
| [`grafana`](#the-grafana-config-template) | Config template | Nothing for this addon's Grafana; an `instance` component for another |
| [`prometheus-server`](#the-prometheus-server-and-loki-config-templates) | Config template | The prometheus addon's data source, or a `datasource` component |
| [`loki`](#the-prometheus-server-and-loki-config-templates) | Config template | The loki addon's data source, or a `datasource` component |

Every o11y-definitions definition takes `grafana`, the vela-prism name of the Grafana to write to, `default` unless
set. grafana-operator's take `instanceSelector`, the labels of the Grafana to write to, which default to this addon's
Grafana. A Grafana other than `default` is an `instance` component with labels of its own, as
[`grafana-access`](#grafana-access) shows.

### What uses it

The Applications using any of its definitions, with [jq](https://jqlang.org):

```shell
kubectl get applications.core.oam.dev -A -o json | jq -r '
  ["grafana-access", "grafana-dashboard", "grafana-datasource", "import-grafana-dashboard",
    "install-datasource-from-addon", "install-datasource-from-config", "install-kubernetes-api-datasource"] as $old |
  .items[] | select([.spec.components[]? | .type, .traits[]?.type] +
    [.spec.workflow.steps[]? | .type, .subSteps[]?.type] | any(IN($old[]))) |
  "\(.metadata.namespace)/\(.metadata.name)"'
```

The 0.x addons' own Applications, such as grafana 0.4.4's `vela-system/addon-grafana`, are among them while those
addons are enabled. And the Configs made from its templates:

```shell
vela config list -t grafana
vela config list -t prometheus-server
vela config list -t loki
```

### The safe order

1. **Enable grafana 1.0.0**, which enables grafana-operator, from 0.4.4 as [Upgrading from
   0.4.4](/addons/catalog/grafana/upgrading) says, or fresh. Enable the prometheus and loki addons for their data
   sources. Leave vela-prism and o11y-definitions enabled.
2. **Add a `garbage-collect` rule, on its own, to each Application** using a `grafana-dashboard`, a
   `grafana-datasource`, a `grafana-access` named `default`, or an `import-grafana-dashboard` step given `data` or an
   `install-kubernetes-api-datasource` step, and wait until it's `running` again. Each section below gives its rule.
3. **Swap the types**, keeping the rule.
4. **Delete the Configs** made from o11y-definitions' templates, once nothing reads them.
5. **Disable o11y-definitions last**, after loki 0.3.2, prometheus-server 0.3.3 and victoria-metric.

Step 2 is the part that matters. A vela-prism object isn't kept in the cluster: it *is* the dashboard, or data source,
in Grafana, found by its uid. Swap a `grafana-dashboard` for a `dashboard` of the same uid and KubeVela deletes the old
object, which deletes the dashboard grafana-operator has just written, until the operator's next resync puts it back,
10 minutes later with the addon. A rule with `strategy: never` keeps the old object, but KubeVela records a rule
against an object only when it applies that object: the rule has to go in with an update that still applies the old
component, before the one that removes it.

A dashboard, from start to finish. Before:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-dashboards
  namespace: default
spec:
  components:
    - name: shop-overview
      type: grafana-dashboard
      properties:
        uid: shop-overview
        data: '{"uid": "shop-overview", "title": "Shop", "panels": []}'
```

The first update adds the rule and nothing else:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-dashboards
  namespace: default
spec:
  components:
    - name: shop-overview
      type: grafana-dashboard
      properties:
        uid: shop-overview
        data: '{"uid": "shop-overview", "title": "Shop", "panels": []}'
  policies:
    - name: keep-grafana-objects
      type: garbage-collect
      properties:
        rules:
          - selector:
              componentTypes: [grafana-dashboard]
            strategy: never
```

Once `vela status shop-dashboards` says `running`, the second swaps the type, with the same uid:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-dashboards
  namespace: default
spec:
  components:
    - name: shop-overview
      type: grafana-operator/v1alpha1/dashboard
      properties:
        uid: shop-overview
        source:
          json: '{"uid": "shop-overview", "title": "Shop", "panels": []}'
  policies:
    - name: keep-grafana-objects
      type: garbage-collect
      properties:
        rules:
          - selector:
              componentTypes: [grafana-dashboard]
            strategy: never
```

Keep the rule for as long as the Application lives: it only ever matches the old objects. Deleting the Application
then leaves the old object alone, and grafana-operator deletes the dashboard with its own.

### Dashboards

#### `grafana-dashboard` component

The safe order's example above. `data` becomes `source.json`, and `uid` stays `uid`. A dashboard can come from a
URL, grafana.com or a ConfigMap too, and go in a folder: see the
[`dashboard`](/addons/catalog/grafana-operator/definitions/grafana-operator-v1alpha1-dashboard) page.

#### `grafana-dashboard` trait

The trait put a dashboard beside a component, adding a data source picker for each data source its JSON's
`__inputs` asks for. Before:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders
  namespace: default
spec:
  components:
    - name: orders
      type: webservice
      properties:
        image: ghcr.io/example/orders:1.0.0
      traits:
        - type: grafana-dashboard
          properties:
            data: |
              {
                "uid": "orders",
                "title": "Orders",
                "__inputs": [{"name": "DS_PROMETHEUS", "type": "datasource", "label": "Prometheus", "pluginId": "prometheus"}],
                "panels": []
              }
```

After, the dashboard is a component of the same Application, and `datasources` names the data source for each input,
in place of a picker. The rule, added in an update of its own first, selects the trait:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders
  namespace: default
spec:
  components:
    - name: orders
      type: webservice
      properties:
        image: ghcr.io/example/orders:1.0.0
    - name: orders-dashboard
      type: grafana-operator/v1alpha1/dashboard
      properties:
        uid: orders
        source:
          json: |
            {
              "uid": "orders",
              "title": "Orders",
              "__inputs": [{"name": "DS_PROMETHEUS", "type": "datasource", "label": "Prometheus", "pluginId": "prometheus"}],
              "panels": []
            }
        datasources:
          - inputName: DS_PROMETHEUS
            datasourceName: Prometheus
  policies:
    - name: keep-grafana-objects
      type: garbage-collect
      properties:
        rules:
          - selector:
              traitTypes: [grafana-dashboard]
            strategy: never
```

`Prometheus` is the data source the prometheus addon ships.

#### `import-grafana-dashboard`

The step fetched a dashboard's JSON once, from `url`, and applied it. Before:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: node-dashboards
  namespace: default
spec:
  components: []
  workflow:
    steps:
      - name: node-exporter
        type: import-grafana-dashboard
        properties:
          uid: node-exporter
          url: https://grafana.com/api/dashboards/1860/revisions/37/download
```

After, grafana-operator fetches it, keeps it as written, and reports its health:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: node-dashboards
  namespace: default
spec:
  components:
    - name: node-exporter
      type: grafana-operator/v1alpha1/dashboard
      properties:
        source:
          grafanaCom:
            id: 1860
            revision: 37
        datasources:
          - inputName: DS_PROMETHEUS
            datasourceName: Prometheus
```

Swap this one in a single update, with no rule, and leave `uid` unset, so the dashboard keeps the uid in its JSON.
From KubeVela 1.10 on, the step fails before it fetches anything when given `url`
(`response.body: cannot convert incomplete value`), and a step that fails never records a rule. So the old dashboard,
where an earlier KubeVela imported one, goes when the swap succeeds, and under a uid of its own the new one isn't
taken with it. A link to the old uid stops working.

The step given `data` in place of `url` still works: keep its uid, and add the rule first, as for a component. A
step's object has no component type, so the rule selects it by name, `<uid>@<grafana>`, such as
`resourceNames: [node-exporter@default]`. A URL other than grafana.com's is `source.url`.

### Data sources

#### `grafana-datasource`

Before, the data source's JSON, any password in it:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders-db-datasource
  namespace: default
spec:
  components:
    - name: orders-db
      type: grafana-datasource
      properties:
        uid: orders-db
        data: |
          {
            "name": "Orders DB",
            "type": "grafana-postgresql-datasource",
            "url": "orders-db.default.svc:5432",
            "user": "grafana",
            "database": "orders",
            "access": "proxy",
            "jsonData": {"sslmode": "disable"},
            "secureJsonData": {"password": "s3cret"}
          }
```

After, each field is a property, and a password comes from a Secret in the Application's namespace, which
grafana-operator reads, so it stays out of the Application and out of what KubeVela records:

```shell
kubectl -n default create secret generic orders-db-grafana --from-literal=password='s3cret'
```

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders-db-datasource
  namespace: default
spec:
  components:
    - name: orders-db
      type: grafana-operator/v1alpha1/datasource
      properties:
        uid: orders-db
        name: Orders DB
        type: grafana-postgresql-datasource
        url: orders-db.default.svc:5432
        user: grafana
        database: orders
        jsonData:
          sslmode: disable
        secrets:
          - field: password
            secretRef:
              name: orders-db-grafana
              key: password
  policies:
    - name: keep-grafana-objects
      type: garbage-collect
      properties:
        rules:
          - selector:
              componentTypes: [grafana-datasource]
            strategy: never
```

Keep the uid: dashboards may name the data source by it.

#### `install-datasource-from-addon` and `install-datasource-from-config`

The steps made a data source for the prometheus-server addon's Prometheus, from its Service or from the Configs
of template `prometheus-server`, and for Loki, from the Configs of template `loki`. Before:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: grafana-datasources
  namespace: vela-system
spec:
  components: []
  workflow:
    steps:
      - name: prometheus
        type: install-datasource-from-addon
        properties:
          type: prometheus
          addonName: addon-prometheus-server
      - name: loki
        type: install-datasource-from-config
        properties:
          type: loki
```

After, nothing: remove the steps. The prometheus addon ships a data source called `Prometheus`, and the loki addon
one called `Loki`, which this addon's Grafana loads by itself, whichever is enabled first. Let KubeVela delete the old
data sources, with no rule: a dashboard still naming one of them needs the new name. On KubeVela 1.12,
`install-datasource-from-config` fails anyway, with `config factory not configured`.

For a Grafana other than this addon's, such as one registered as in [`grafana-access`](#grafana-access), the data
source is a `datasource` component, with the
[`endpoint`](/addons/catalog/prometheus/definitions/prometheus-v1alpha1-endpoint) source giving the prometheus
addon's address:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: cloud-datasources
  namespace: default
  annotations: {app.oam.dev/cel-expressions: "true"}
spec:
  sources:
    - name: prom
      type: prometheus/v1alpha1/endpoint
  components:
    - name: prometheus
      type: grafana-operator/v1alpha1/datasource
      properties:
        name: Prometheus
        type: prometheus
        url: '$(source.prom.url)'
        instanceSelector:
          grafana: cloud
```

#### `install-kubernetes-api-datasource`

The step gave Grafana a Kubernetes API data source, with a ServiceAccount token in its header. The token passed
through the workflow into what KubeVela records, and anyone who could view a dashboard could query any object the
ServiceAccount could read, Secrets included. It has no replacement, on purpose. Before:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: grafana-kubernetes
  namespace: vela-system
spec:
  components: []
  workflow:
    steps:
      - name: kubernetes-api
        type: install-kubernetes-api-datasource
```

After, nothing. The step's ServiceAccount, `grafana` in `o11y-system` unless set, is this addon's Grafana's own, so
first add a rule that keeps it, in an update of its own:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: grafana-kubernetes
  namespace: vela-system
spec:
  components: []
  workflow:
    steps:
      - name: kubernetes-api
        type: install-kubernetes-api-datasource
  policies:
    - name: keep-grafana-service-account
      type: garbage-collect
      properties:
        rules:
          - selector:
              resourceTypes: [ServiceAccount]
              resourceNames: [grafana]
            strategy: never
```

Once it's `running`, delete the Application. KubeVela deletes the data source and the token Secret, `grafana-autogen`,
and leaves the ServiceAccount. Where the step is one of many in an Application, remove the step instead.

### Grafanas

#### `grafana-access`

The component registered a Grafana with vela-prism, its credentials in the Application. Named `default`, it's this
addon's Grafana, which grafana 1.0.0 registers itself, so remove the component. vela-prism's registration *is* the
admin Secret, `grafana.default`, which this addon reads, so add the rule `componentTypes: [grafana-access]` in an
update of its own first, or removing the component deletes it.

Any other name is a Grafana of your own. Before:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: grafana-cloud
  namespace: default
spec:
  components:
    - name: cloud
      type: grafana-access
      properties:
        name: cloud
        endpoint: https://example.grafana.net
        token: glsa_example
```

After, the token is in a Secret, and grafana-operator signs in with it:

```shell
kubectl -n default create secret generic grafana-cloud --from-literal=token='glsa_example'
```

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: grafana-cloud
  namespace: default
spec:
  components:
    - name: cloud
      type: grafana-operator/v1alpha1/instance
      properties:
        url: https://example.grafana.net
        labels:
          grafana: cloud
        auth:
          apiKey:
            secretRef:
              name: grafana-cloud
```

A dashboard or data source that had `grafana: cloud` now has `instanceSelector: {grafana: cloud}`. Move those first,
then this: no rule, since nothing reads vela-prism's copy of the token by then, and KubeVela deletes it.

#### The `grafana` Config template

grafana 1.0.0 writes the Config `grafana-vela` itself, with Grafana's address and nothing else, which is what
VelaUX's Grafana link reads. Leave it. Any other Config of template `grafana` registered a Grafana of your own, as
`grafana-access` did. Before:

```shell
vela config create grafana-cloud -t grafana endpoint=https://example.grafana.net auth.token=glsa_example
```

After, the same `instance` component and Secret as [`grafana-access`](#grafana-access), then, once its dashboards
and data sources have moved:

```shell
vela config delete grafana-cloud
```

#### The `prometheus-server` and `loki` Config templates

prometheus-server 0.3.3 and loki 0.3.2 wrote `prometheus-vela` and `loki-vela` for the data source steps to read,
and a Config of your own did the same for a Prometheus or Loki elsewhere. Before:

```shell
vela config create metrics -t prometheus-server url=https://metrics.example.com auth.username=grafana auth.password=s3cret
```

After, the prometheus and loki addons ship their own data sources, and one elsewhere is a `datasource` component, its
password in a Secret:

```shell
kubectl -n default create secret generic metrics-grafana --from-literal=password='s3cret'
```

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: metrics-datasource
  namespace: default
spec:
  components:
    - name: metrics
      type: grafana-operator/v1alpha1/datasource
      properties:
        name: Metrics
        type: prometheus
        url: https://metrics.example.com
        basicAuthUser: grafana
        secrets:
          - field: basicAuthPassword
            secretRef:
              name: metrics-grafana
              key: password
```

A Loki elsewhere is the same with `type: loki`. An app that read the Prometheus address from a Config reads it from
the prometheus addon's [`endpoint`](/addons/catalog/prometheus/definitions/prometheus-v1alpha1-endpoint) source.
Then delete the Configs, while their templates are still there:

```shell
vela config delete metrics
vela config delete prometheus-vela
vela config delete loki-vela
```

### Disabling o11y-definitions

Disable it last, once [What uses it](#what-uses-it) finds nothing but the 0.x addons' own Applications, and after
those addons: prometheus-server 0.3.3, victoria-metric, and grafana and loki while they're still 0.4.4 and 0.3.2 (1.0.0
of each doesn't use it). Then:

```shell
vela addon disable o11y-definitions
```

The 0.x addons name o11y-definitions as a dependency in a way the disable doesn't check, so nothing stops it going
first and taking the definitions their own Applications use. Disabling deletes the definitions, so an Application
still on one fails at its next update. It deletes the Config templates too, leaving any Config still made from one in
place, with no template to edit it.

Leave vela-prism enabled: it serves VelaUX more than Grafana.
