---
title: Backstage
---

The backstage addon puts your KubeVela Applications in [Backstage](https://backstage.io), the CNCF developer portal.
It installs Backstage from the project's chart, and a small connector beside KubeVela that lists your Applications as
Backstage entities: each Application a System, each of its components a Component, with the workloads it runs in the
Component's Kubernetes tab and a link back to it in VelaUX. Software templates write new Applications from a form: the
shipped one, or one per component type drawn from VelaUX's definitions.

```
Application ──> connector (vela-system) ── catalog YAML ──> Backstage (backstage)
                                                              │ Kubernetes tab: reads the hub
                                                              v
                                                         the Application's pods, Deployments, Services
```

Backstage reads the connector as an ordinary `url` Location, so any Backstage image takes the Applications in, the
stock one included, with no plugin of its own. Two traits shape what it shows: `backstage` sets a component's type,
owner, lifecycle, links and annotations, and `backstage-location` has Backstage read more catalog files, such as the
Groups, Users and APIs a team keeps in git.

## Install

The addon is in the catalog's experimental registry:

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable backstage
```

This installs the Backstage chart `2.13.0` from `https://backstage.github.io/charts` into the `backstage` namespace on
the hub, running upstream's stock image `ghcr.io/backstage/backstage:1.55.2`, pinned by digest, with its catalog in
memory. The connector runs in `vela-system`, as `backstage-plugin-vela`, on `ghcr.io/kubevela/backstage-connector`
(`connectorImage`). Check they're running:

```shell
vela status addon-backstage -n vela-system
```

Then open it through a port-forward, and sign in as a guest:

```shell
kubectl port-forward -n backstage svc/backstage 7007:7007
```

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later.

:::warning
The defaults are for trying Backstage out. Anyone who reaches Backstage can sign in as a guest, with the stock image's
allow-all permissions, and the catalog lives in the pod's memory. Before you put it where others can reach it, give it
a [database](#database), [your own image](#your-own-image), and [sign-in](#sign-in) through your identity provider.
:::

## What shows up in the catalog

Within a couple of minutes of an Application running, Backstage lists:

- a **System** named after the Application, in a Backstage namespace of the Application's namespace;
- a **Component** for each component, named `<application>-<component>` and titled with the component's name, so two
  Applications with a `frontend` each never collide;
- a **Location** for each component with the `backstage-location` trait.

Every entity links to its Application in VelaUX when `velauxURL` is set:

```shell
vela addon enable backstage velauxURL=https://velaux.example.com
```

An Application's annotations fill in what its System says, and its components' defaults:

| Annotation | What it sets |
| --- | --- |
| `backstage.oam.dev/owner` | The owner, as `shop-team` or `group:default/shop-team`. Default: `group:default/kubevela`, a Group the addon ships |
| `backstage.oam.dev/domain` | The System's Domain. Default: `domain:default/kubevela`, which the addon ships too |
| `backstage.oam.dev/system` | The System its components belong to, if not the Application's own |
| `backstage.oam.dev/description`, `title`, `tags` | The System's description, title, and tags (comma separated) |
| `backstage.oam.dev/catalog: "false"` | Leave the Application out of the catalog altogether |

The Applications in `vela-system`, the addons' own, are left out, so the catalog holds your teams' Applications only.
List them too with `systemApplications=true`.

Delete an Application and its entities go at the catalog's next pass, in a few minutes.

Each Component carries `backstage.io/kubernetes-label-selector` for the labels KubeVela puts on its workloads, so its
**Kubernetes** tab lists the pods, Deployments, ReplicaSets, Services and the rest, with restarts and events, read from
the hub through a read-only role on workload kinds (never Secrets or ConfigMaps). `kubernetes=false` leaves the role
out. The tab shows the hub's workloads only: a component dispatched to another cluster shows there in VelaUX.

## The traits

See [backstage](/addons/catalog/backstage/definitions/backstage) and [backstage-location](/addons/catalog/backstage/definitions/backstage-location). In short:

```yaml
traits:
  - type: backstage
    properties:
      type: website
      owner: group:default/shop-team
      lifecycle: production
      links:
        - url: https://shop.example.com
          title: Shop
```

Neither trait renders anything: the connector reads them from the Application. So they work the same whatever the
component runs.

## VelaUX as the catalog source

By default the connector lists the Applications on its own cluster. With `catalog.source=velaux` it reads them from
VelaUX instead: a plain VelaUX's own, or every hub joined to a VelaUX Global Portal, in one catalog.

```shell
vela addon enable backstage catalog.source=velaux \
  catalog.velaux.url=https://velaux-portal-server.vela-system.svc:8443 \
  velauxURL=https://velaux.example.com
```

The connector stays where it was, at the same address, so Backstage's config doesn't change. It becomes a relay: it
hands each read on to VelaUX with a service key, since Backstage has no way to send one itself. VelaUX picks the
Applications, and they come out as the connector would have written them, with a few things only VelaUX knows:

| | `connector` | `velaux`, a plain VelaUX | `velaux`, a Global Portal |
| --- | --- | --- | --- |
| Names | `shop`, `shop-frontend` | the same | `eu.shop`, `eu.shop-frontend`: the hub first |
| Which Applications | every one on the cluster | those in the projects the key may read | the same, on every hub the key reaches |
| Open in VelaUX | `<velauxURL>/applications/<name>` | the Application's name in VelaUX | `<portal>/hubs/<hub>/applications/<name>` |
| Domain | `kubevela` | `kubevela` | one per hub, named after it |
| Health | `kubevela.io/health` and `kubevela.io/workflow-phase` | the same | the same |

VelaUX's own public URL wins over `velauxURL` for the links, where it has one.

### The key

The key is VelaUX's, made for a service account and held to the `catalog-reader` permission set, which reads projects
and their Applications and nothing else. On a plain VelaUX, make the service account, grant it `catalog-reader` in the
projects Backstage should list (or `*` for all of them), and make it a service key on the **Service Keys** page. On a
Global Portal, make both on the portal; each hub grants the portal's account through its own install, so nobody grants
it by hand on every hub:

```yaml
# The velaux addon, or the chart, on each hub
portalCatalogAccount: backstage
```

Put the key in a Secret in `vela-system`, with VelaUX's CA where it isn't publicly trusted (the portal's own is in
`velaux-portal-server-tls`):

```shell
kubectl create secret generic backstage-velaux-key -n vela-system \
  --from-literal=key=vsk_... \
  --from-file=ca.crt=velaux-ca.crt
```

The connector reads the Secret through the API, never through a parameter, so the key is in no rendered object, no
ResourceTracker and no revision. It reads it again at most once a minute, so the Secret can be made after the addon
and rotated without a restart. `catalog.velaux.keySecret` names another Secret.

### When a hub is down

A hub that can't be read answers 503, and Backstage keeps that hub's entities as they were until it answers again;
the other hubs carry on. A Secret that isn't there yet does the same, for the whole catalog. What Backstage shows is as
fresh as its last read, a couple of minutes behind at most: the VelaUX link is the live view.

A hub whose VelaUX is too old to serve a catalog is left out, and the portal logs it once.

### The Kubernetes tab across hubs

Each entity from a Global Portal names its hub's cluster in `backstage.io/kubernetes-cluster`, so the Kubernetes tab
asks that cluster alone. Tell Backstage about the other hubs, each by its name, and name the one it runs on after its
hub too:

```shell
vela addon enable backstage catalog.source=velaux ... \
  kubernetesLocalName=eu \
  'kubernetesClusters[0].name=us' \
  'kubernetesClusters[0].url=https://us.example.com:6443' \
  'kubernetesClusters[0].secret=backstage-cluster-us'
```

On each other hub, give Backstage the read-only role the addon makes on its own cluster, and a token for it:

```yaml
apiVersion: v1
kind: ServiceAccount
metadata:
  name: backstage
  namespace: vela-system
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: backstage-kubernetes-read
rules:
  - apiGroups: [""]
    resources: [pods, pods/log, services, limitranges, resourcequotas]
    verbs: [get, list, watch]
  - apiGroups: [apps]
    resources: [deployments, replicasets, statefulsets, daemonsets]
    verbs: [get, list, watch]
  - apiGroups: [batch]
    resources: [jobs, cronjobs]
    verbs: [get, list, watch]
  - apiGroups: [autoscaling]
    resources: [horizontalpodautoscalers]
    verbs: [get, list, watch]
  - apiGroups: [networking.k8s.io]
    resources: [ingresses]
    verbs: [get, list, watch]
  - apiGroups: [metrics.k8s.io]
    resources: [pods]
    verbs: [get, list]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: backstage-kubernetes-read
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: ClusterRole
  name: backstage-kubernetes-read
subjects:
  - kind: ServiceAccount
    name: backstage
    namespace: vela-system
---
apiVersion: v1
kind: Secret
metadata:
  name: backstage-token
  namespace: vela-system
  annotations:
    kubernetes.io/service-account.name: backstage
type: kubernetes.io/service-account-token
```

Then copy its `token` and `ca.crt` into the Secret `kubernetesClusters` names, in Backstage's namespace:

```shell
kubectl --context us get secret backstage-token -n vela-system -o go-template='{{.data.token | base64decode}}' > token
kubectl --context us get secret backstage-token -n vela-system -o go-template='{{index .data "ca.crt" | base64decode}}' > ca.crt
kubectl --context eu create secret generic backstage-cluster-us -n backstage --from-file=token --from-file=ca.crt
```

The tab shows what runs on the hub. A component a hub dispatches on to another cluster shows an empty tab; VelaUX
shows where it runs.

## Database

`database` picks where Backstage keeps its catalog and the rest of its state:

| `database` | What it is | Good for |
| --- | --- | --- |
| `memory` (default) | In the pod. Gone on a restart: the catalog fills again from the connector and the files within minutes, but software template runs and anything registered by hand are lost | Trying it out |
| `cloudnativePG` | A Postgres cluster the addon makes beside Backstage, through the [cloudnative-pg](/addons/catalog/cloudnative-pg) addon, which comes in as a dependency | A team's own Backstage |
| `external` | A Postgres you run | Where Postgres is run for you |

```shell
vela addon enable backstage database=cloudnativePG
vela addon enable backstage database=cloudnativePG cloudnativePG.instances=3 cloudnativePG.storage=20Gi
```

The cluster, `backstage-db` by default, comes up first, then Backstage, reading the user and password from the Secret
CloudNativePG keeps for it. Disabling the addon deletes the cluster and its data with it: for data you keep, make the
cluster in an Application of your own and point `external` at it.

```shell
kubectl create secret generic backstage-pg -n backstage --from-literal=username=backstage --from-literal=password=...
vela addon enable backstage database=external external.host=postgres.db.svc external.secret=backstage-pg
```

For a CloudNativePG cluster of your own, `host` is its name with `-rw` after it and `secret` its name with `-app` after
it. The database (`external.database`, `backstage` by default) must exist already; Backstage keeps each plugin in a
schema of its own there, so the user needs no right to create databases.

With Postgres, `replicas` can go above 1, and `highAvailability=true` adds a PodDisruptionBudget to keep one running
through node drains:

```shell
vela addon enable backstage database=cloudnativePG replicas=2 highAvailability=true
```

## Exposing it

Backstage only answers at the address it is told, so set `url` to how browsers reach it, or let the addon work it out
from `gateway` or `ingress`:

```shell
# Through a Gateway API route, at https://backstage.example.com
vela addon enable backstage gateway.host=backstage.example.com gateway.parentRef.name=edge gateway.parentRef.namespace=gateway-infra

# Through an Ingress, with TLS from a Secret in the backstage namespace
vela addon enable backstage ingress.host=backstage.example.com ingress.tlsSecret=backstage-tls
```

Without either, `url` is `http://localhost:7007`, for a port-forward. Behind something else, set `url` yourself.

## Your own image

The stock image is upstream's `create-app`, built as is: it has the catalog, the scaffolder with GitHub publishing,
the Kubernetes plugin, guest sign-in and allow-all permissions, and can't take plugins of its own. A team's own image,
built with `npx @backstage/create-app` and its plugins, goes in `image`, and everything the addon wires in (config,
database, catalog, Kubernetes) works with it:

```shell
vela addon enable backstage image=registry.example.com/platform/backstage:1.4.0
```

Backstage loads its config in three layers, each winning over the one before:

1. the image's own files, `imageConfigFiles` (`app-config.yaml` by default);
2. the addon's: the URL, the database, the connector's catalog, the Group, Domain and template, and Kubernetes;
3. `appConfig`, your own.

```shell
vela addon enable backstage appConfig.organization.name=Acme
```

In VelaUX, the App Config field takes it as YAML. Never put a secret in `appConfig`: reference a variable from the credentials Secret as
`${NAME}` instead.

## Credentials

Backstage reads credentials from the Secret `credentialsSecret` names, `backstage-credentials` in Backstage's namespace
by default, as environment variables, one per key in `credentialKeys`. Every key is optional, so Backstage starts
without the Secret. The default key is `GITHUB_TOKEN`, which the stock image's GitHub integration reads, for publishing
from the software template and reading catalog files from private repositories:

```shell
kubectl create secret generic backstage-credentials -n backstage --from-literal=GITHUB_TOKEN=ghp_...
```

Add a key to `credentialKeys` for anything your own `appConfig` reads, such as a sign-in provider's client secret, as
[Sign-in](#sign-in) does.

## Sign-in

Guest sign-in is on by default, which is fine behind a port-forward and nowhere else. The stock image signs in as a
guest only, so signing people in through your identity provider takes your own image with an auth provider module.
With the [dex](/addons/catalog/dex) addon, or Keycloak, that's the OIDC provider:

1. In your image's backend, `packages/backend/src/index.ts`, add the OIDC module:

   ```ts
   backend.add(import('@backstage/plugin-auth-backend-module-oidc-provider'));
   ```

   and in the frontend, an OIDC entry on the sign-in page (Backstage's
   [OIDC guide](https://backstage.io/docs/auth/oidc) has the few lines).

2. Register a client with the provider, with the callback `<url>/api/auth/oidc/handler/frame`, and put its secret in
   the credentials Secret:

   ```shell
   kubectl create secret generic backstage-credentials -n backstage \
     --from-literal=GITHUB_TOKEN=ghp_... --from-literal=OIDC_CLIENT_SECRET=...
   ```

3. Enable the addon with the image, guest sign-in off, and the provider in `appConfig`:

   ```yaml
   image: registry.example.com/platform/backstage:1.4.0
   guestSignIn: false
   credentialKeys: [GITHUB_TOKEN, OIDC_CLIENT_SECRET]
   appConfig:
     auth:
       environment: production
       providers:
         oidc:
           production:
             metadataUrl: https://dex.example.com/dex/.well-known/openid-configuration
             clientId: backstage
             clientSecret: ${OIDC_CLIENT_SECRET}
             prompt: auto
             signIn:
               resolvers:
                 - resolver: emailLocalPartMatchingUserEntityName
   ```

The resolver signs a person in as the catalog User whose name is their email's local part, so the Users must be in the
catalog: a team's org file read through `backstage-location`, or Backstage's GitHub or LDAP org providers.

## The KubeVela Application template

Backstage's **Create** page lists the KubeVela Application template. It asks for a name, namespace, owner, a component
type (webservice or worker), image, port and replicas, and writes an Application with the `backstage` trait. The run's
output shows the YAML to apply with `vela up -f app.yaml`, and a link to it in VelaUX when `velauxURL` is set. Once it
runs, it shows up in the catalog by itself.

With **Publish to GitHub** ticked and a repository picked, it also pushes the Application to a new GitHub repository,
for Flux or Argo CD to deploy from. That needs `GITHUB_TOKEN` in the [credentials](#credentials).
`softwareTemplates=false` leaves every template out, VelaUX's too.

## Software templates from VelaUX's definitions

With `templates.source=velaux`, the shipped template makes way for one per component type, drawn by VelaUX from the
definition's own parameters and form hints. It needs `catalog.source=velaux`: the templates come through the same relay
and key as the catalog.

```shell
vela addon enable backstage catalog.source=velaux \
  catalog.velaux.url=https://velaux-portal-server.vela-system.svc:8443 \
  templates.source=velaux
```

Each template has four pages:

| Page | What it asks |
| --- | --- |
| Application | The name, the namespace (only those of VelaUX environments the key may read, each labelled with its env and project), an owner from the catalog, a description |
| The definition's own | Its parameters, in VelaUX's order, split into pages by `+ui:section`, with `+ui:advanced` fields on an **Advanced** page of their own |
| Traits | A row per trait, each a choice from `templates.traits` that applies to the component's workload, with that trait's own fields |
| Repository | **Publish to GitHub**, and the repository, as the shipped template had it |

The run writes the Application as `app.yaml` and shows its YAML to apply with `vela up -f app.yaml`, or to commit where
Flux or Argo CD deploys from; once it runs, it shows up in the catalog by itself. A name already taken in that namespace
ends the run with **Not written**, and nothing else. On a Global Portal each hub has a set of its own, titled
**Web Service (eu)** and named `eu.kubevela-webservice`, offering that hub's namespaces.

`templates.components` names the component types that get a template, and `templates.traits` the traits each offers;
`"*"` is every one. A type is left out when it is abstract, retired, hidden, needs an addon that isn't enabled, or can't
be used in any namespace the key may read. So is one with a required field the form can't ask for, such as a secret or
free-form YAML: VelaUX logs which and why, once.

VelaUX's hints carry over:

| VelaUX | Backstage |
| --- | --- |
| `+ui:label`, `+usage`, `+ui:placeholder` | The field's title, help and placeholder |
| A default | Ticked or chosen for a boolean or a choice; a placeholder (`Default: 80`) for anything else, so an untouched field stays out of the YAML and the definition's own default applies |
| `+ui:optionLabel`, `+ui:optionsFrom` clusters or envs | A labelled choice |
| `+ui:type=CPU` or `Memory` | A text field with an example (`500m`, `512Mi`) |
| `+ui:showWhen` on a sibling | The field appears when the condition holds |
| `+ui:oneOf` | A choice between the shapes |
| `+ui:hidden`, secrets, free-form YAML | Left out when optional; the template is left out when required |

The key needs `schema-reader` beside `catalog-reader`: without it the templates read answers 403, Backstage keeps what
it last read, and the catalog carries on. On a Global Portal each hub's install grants the portal's account both.
A hub whose VelaUX is too old to serve templates is left out of the index, its catalog still read.

## A Backstage that runs elsewhere

`chartInstall=false` runs the connector alone, for a Backstage you run another way. Make its Service reachable with
`serviceType`, and add it to that Backstage as a `url` Location, with its host allowed for reading:

```shell
vela addon enable backstage chartInstall=false serviceType=LoadBalancer
```

```yaml
backend:
  reading:
    allow:
      - host: backstage-connector.example.com
catalog:
  locations:
    - type: url
      target: http://backstage-connector.example.com:8080/catalog-info.yaml
```

The connector still serves the JSON array at `/` that the `backstage-plugin-kubevela` entity provider reads, for an
image built with it, unless it relays [VelaUX](#velaux-as-the-catalog-source).

## Installing with Flux or Argo CD

`installWith=flux` installs the chart through a Flux HelmRelease and `installWith=argo` through an Argo CD Application,
with the [fluxcd](/addons/catalog/fluxcd) addon 4.0.0 or the [argocd](/addons/catalog/argocd) addon 1.0.0 or later
coming in as a dependency. Changing it on a running addon hands the release over in place.

## Chart values

`values` is a free-form override of the chart's values, applied over what the parameters set, such as
`values.backstage.podAnnotations`. Nothing checks them, so use it at your own risk. Secrets in `values` are refused,
since KubeVela would keep them in plain text. `version` is the chart's, exact or a range within major 2 at `2.10.0` or
later; it doesn't pick the Backstage version, `image` does.

## What disabling leaves

Disabling the addon uninstalls Backstage and the connector, and with `database=cloudnativePG` deletes the Postgres
cluster and its data. It leaves the `backstage` namespace, the credentials Secret, and an `external` database. The
addon has no CRDs. It refuses while an Application still uses one of its traits.

See [Upgrading](./upgrading.md) if you ran an earlier addon, and [Already running Backstage?](./already-running.md)
if Backstage is on the cluster already.
