# backstage-connector

The connector the backstage addon runs in `vela-system`, as the component `backstage-plugin-vela`. It lists
Applications and serves them as Backstage catalog entities: each Application a System, each component a Component,
each `backstage-location` trait a Location.

| Path | Serves |
| --- | --- |
| `/catalog-info.yaml` | The entities as multi-document YAML, for Backstage to read as a plain `url` Location. Components are named `<app>-<component>`, carry the Kubernetes plugin's label selector and namespace, and link to VelaUX with `--velaux-url` |
| `/` | The same entities as a JSON array, for the `@kubevela-contrib/plugin-kubevela-backend` entity provider module |
| `/healthz` | `ok`, for the probes |

Both catalog paths take `?ns=<namespace>`. An Application annotated `backstage.oam.dev/catalog: "false"` is left out.
Each System carries `kubevela.io/health` (`healthy`, `unhealthy`, `progressing`, `suspended` or `failed`, as VelaUX
words it) and `kubevela.io/workflow-phase`; each Component carries its own `kubevela.io/health`.

## Relaying VelaUX's catalog

With `--source=velaux` it lists nothing itself: it relays the catalog VelaUX serves, a hub's own or every hub of a
Global Portal, with a service key Backstage has no way to send. `/<path>` goes to
`<--velaux-api>/api/v1/catalog/backstage/<path>`, with `excludeNamespaces` and `linkBase` (from `--velaux-url`) added
where the read does not carry them. `If-None-Match`, `ETag`, `Retry-After`, the status code and VelaUX's message are
passed through as they are, so a hub that is down answers 503 and Backstage keeps its entities.

The key is read through the API from `--velaux-key-secret` (key `key`, and VelaUX's CA under `ca.crt` where it is not
publicly trusted), again at most once a minute, so a rotated key needs no restart. A Secret that is not there answers
503 naming it. `/` answers 404: the entity provider module's JSON is served only with `--source=connector`.

| Flag | Default | Does |
| --- | --- | --- |
| `--addr` | `:8080` | Address to serve on |
| `--velaux-url` | none | VelaUX base URL; each System and Component links to its Application there |
| `--exclude-namespaces` | `vela-system` | Comma-separated namespaces whose Applications are left out; empty lists every namespace |
| `--source` | `connector` | `connector` lists this cluster's Applications; `velaux` relays VelaUX's catalog |
| `--velaux-api` | none | With `--source=velaux`, the VelaUX or Global Portal address to read |
| `--velaux-key-secret` | none | With `--source=velaux`, the key's Secret, as `name` in the connector's namespace or `namespace/name` |

It reads Applications with `list` on `applications.core.oam.dev`, or with `--source=velaux` only its one Secret with
`get`, from the in-cluster account or `KUBECONFIG`.

## Where it came from

It started as the connector in [kubevela-contrib/backstage-plugin-kubevela](https://github.com/kubevela-contrib/backstage-plugin-kubevela)
(Apache 2.0, as this repository), whose entity provider module still reads `/`; the 1.2.0 addon ran that
repository's `oamdev/backstage-plugin-kubevela` image. Credit for the original goes to its authors. It was taken from
there at 92f3edd and has grown the catalog YAML, the namespace filter, health, the VelaUX relay and a newer build since, here beside the addon,
so the two version together.

## Build and test

```shell
go test ./...
docker build -t backstage-connector:dev .
```

It is its own Go module, so the repository's root `go build ./...` leaves it out.

## The image

The `Backstage connector image` workflow builds it for `linux/amd64` and `linux/arm64`. A pull request builds it
without pushing; a push to `master` that changes `connector/` publishes `ghcr.io/kubevela/backstage-connector:sha-<short sha>`.
To publish a version, a maintainer pushes a tag named after it:

```shell
git tag backstage-connector-v0.4.0
git push upstream backstage-connector-v0.4.0
```

which publishes `ghcr.io/kubevela/backstage-connector:v0.4.0`, the addon's `connectorImage` default. For a new
version, point that default in `parameter.cue` at it and bump the addon's version in `metadata.yaml`.
