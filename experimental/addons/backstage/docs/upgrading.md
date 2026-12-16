---
title: Upgrading
---

## From 2.1.0 to 2.2.0

2.2.0 adds software templates drawn from VelaUX's definitions. With the defaults nothing changes: the config and
catalog files are 2.1.0's byte for byte, so Backstage doesn't even roll, and the shipped template stays.

```shell
vela addon upgrade backstage --version 2.2.0
```

To switch to VelaUX's templates, the key needs `schema-reader` as well as `catalog-reader`. On a plain VelaUX, grant
it to the key's service account on the **Permission Sets** page; on a Global Portal, upgrading each hub's VelaUX grants
the portal's account both through `portalCatalogAccount`. Then:

```shell
vela addon enable backstage --version 2.2.0 templates.source=velaux
```

The shipped template goes and the generated ones appear. Runs of the shipped template stay in Backstage's history.
To go back to 2.1.0, set `templates.source=shipped` and drop the `templates` settings first: 2.1.0 doesn't know them.

## From 2.0.0 to 2.1.0

2.1.0 adds VelaUX as a catalog source and the Kubernetes tab across hubs. With the defaults nothing changes but the
connector's image, `v0.5.0`, updated in place: the same component, the same Location, the same entities, each System
and Component gaining `kubevela.io/health` (and the System `kubevela.io/workflow-phase`).

```shell
vela addon upgrade backstage --version 2.1.0
```

Switching to `catalog.source=velaux` afterwards keeps Backstage's Location, so nothing is orphaned by the switch
itself. What the entities are called decides the rest:

| Switching to `velaux` on | What Backstage does |
| --- | --- |
| A plain VelaUX | The same names: entities update in place. They gain the right link to VelaUX, where its name differs from the Application's |
| A Global Portal | New names, `<hub>.<name>`: the old entities go and the hub's appear. Anything written by hand that refers to `component:shop/shop-frontend` needs `component:shop/eu.shop-frontend` |
| Back to `connector` | The reverse, as cleanly |

To go back to 2.0.0, set `catalog.source=connector` and drop the `catalog`, `kubernetesClusters` and
`kubernetesLocalName` settings first: 2.0.0 doesn't know them.

## From 1.2.0

2.0.0, and so 2.1.0, replaces the experimental 1.2.0 in place: the same addon name, the same two traits, and every 1.2.0 parameter
still accepted. Upgrade with the experimental registry added:

```shell
vela addon upgrade backstage --version 2.0.0
```

### What moves

| 1.2.0 | 2.0.0 |
| --- | --- |
| Backstage as a webservice in `vela-system`, from the `oamdev/backstage` demo image | Backstage from the project's chart in the `backstage` namespace, on upstream's stock image. KubeVela removes the old Deployment and Service from `vela-system` |
| The connector `backstage-plugin-vela` in `vela-system`, from `oamdev/backstage-plugin-kubevela` | The same component, updated in place: a newer image, `ghcr.io/kubevela/backstage-connector`, that also serves catalog YAML, the same ServiceAccount and binding. With `imageRegistry`, mirror the new image |
| The `backstage` and `backstage-location` traits | The same names and fields, updated in place, so Applications using them keep working |

Nothing is lost: 1.2.0 kept its catalog in memory, and 2.0.0 fills its own from the same Applications within a couple
of minutes. Its address moves with it: port-forward `svc/backstage` in the `backstage` namespace, or set `url`,
`gateway` or `ingress` (see [Exposing it](./index.md#exposing-it)). Components now appear as `<application>-<component>`,
titled with the component's name.

1.2.0 listed the Applications in `vela-system` too, the addons' own among them; 2.0.0 leaves them out.
`systemApplications=true` lists them again.

### Parameters

| 1.2.0 parameter | In 2.0.0 |
| --- | --- |
| `serviceType` | The same: Backstage's Service, or with `pluginOnly` the connector's |
| `image` | The same, with a new default. An image of your own carries over: see below |
| `pluginOnly=true` | Still accepted, as `chartInstall=false`: the connector alone, with its Service of `serviceType` |
| `cpu`, `memory` | Still accepted: the connector's requests and limits, where `connectorResources` is unset |
| `backstageapp.cpu`, `backstageapp.memory` | Still accepted: Backstage's requests and limits, where `resources` is unset. 500Mi, 1.2.0's default, is too little for current Backstage; drop it for the new default, a 512Mi request and a 1Gi limit |
| `name`, `clusters` | Accepted and ignored: the addon's Application is `addon-backstage`, and Backstage and the connector run on the hub, where the Applications are |

An upgrade with `namespace=vela-system` is refused: the chart's `backstage` Deployment and Service would land on 1.2.0's
before KubeVela removes them, and Helm refuses objects it doesn't own. Upgrade with the default namespace first, then
move it if you need to.

### An image of your own

An image built on the `backstage-plugin-kubevela` entity provider module keeps working: the connector still serves the
JSON array at `/` that the module reads. The addon's catalog Location reads the same Applications as YAML too, so turn
one of them off, or each Application shows up twice: drop the module from your image (the stock image needs nothing),
or remove the addon's Location in `appConfig`:

```yaml
catalog:
  locations: []
```

That removes the Group, Domain and template Locations with it, since Backstage replaces a list rather than adding to
it; list the ones you keep.
