# backstage (experimental)

Puts your KubeVela Applications in [Backstage](https://backstage.io), the CNCF developer portal. Installs Backstage from
the project's chart at `https://backstage.github.io/charts` into the `backstage` namespace on the hub, on upstream's
stock image pinned by digest, and a connector in `vela-system` that lists your Applications (not the addons' own) as
Backstage catalog YAML: each Application a System, each component a Component, with its workloads in the Kubernetes tab
and a link to it in VelaUX. Software templates write new Applications: the shipped one, or one per component type from VelaUX's definitions.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable backstage
kubectl port-forward -n backstage svc/backstage 7007:7007   # then open http://localhost:7007 and sign in as a guest
vela addon enable backstage velauxURL=https://velaux.example.com   # link each entity to its Application in VelaUX
vela addon enable backstage database=cloudnativePG replicas=2 highAvailability=true   # Postgres through the cloudnative-pg addon
vela addon enable backstage image=registry.example.com/platform/backstage:1.4.0 guestSignIn=false   # your own image
vela addon enable backstage installWith=flux   # through a Flux HelmRelease; needs the fluxcd addon 4.0.0 or later
vela addon enable backstage catalog.source=velaux catalog.velaux.url=https://velaux-portal-server.vela-system.svc:8443   # every hub of a VelaUX Global Portal, through a service key
```

| Definition | Type | What it is |
| --- | --- | --- |
| `backstage` | Trait | Sets the component's type, owner, lifecycle, links and annotations in Backstage's catalog |
| `backstage-location` | Trait | Has Backstage read more catalog files, such as a team's Groups and Users in git |

The defaults are for trying Backstage out: guest sign-in for anyone who reaches it, and the catalog in memory. The guide
covers a database, an image of your own, and sign-in through Dex or Keycloak.

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. Secrets in `values` are refused, since KubeVela would keep them
in plain text. `version` is the chart's, exact or a range within major 2 at `2.10.0` or later. Disabling the addon
leaves the `backstage` namespace and the credentials Secret, and deletes a CloudNativePG database the addon made.

See [docs/index.md](docs/index.md) for the guide, and [docs/upgrading.md](docs/upgrading.md) for the moves from 1.2.0 and 2.0.0.

## The connector

`connector/` holds the connector's source, its own Go module, and its Dockerfile. It started in
[kubevela-contrib/backstage-plugin-kubevela](https://github.com/kubevela-contrib/backstage-plugin-kubevela) and lives
here so the addon and the connector version together. The addon loader reads only the files it knows, so `vela addon
enable` passes over the Go source.

The `Backstage connector image` workflow tests it and builds `ghcr.io/kubevela/backstage-connector`; a maintainer
publishes a version by pushing its tag:

```shell
git tag backstage-connector-v0.4.0
git push upstream backstage-connector-v0.4.0
```

The `connectorImage` default is `ghcr.io/kubevela/backstage-connector:v0.4.0`, so that tag has to be pushed before the
addon is published. For a new version, point the default in `parameter.cue` at it and bump the addon's version in
`metadata.yaml`. See [connector/README.md](connector/README.md) for what it serves and its flags.

## Tests

```shell
vela def test experimental/addons/backstage
(cd experimental/addons/backstage/connector && go test ./...)
```
