# ClickStack

Installs [ClickStack](https://clickhouse.com/docs/use-cases/observability/clickstack), ClickHouse's observability
stack, as a home for the platform's logs: ClickHouse stores them and HyperDX searches them. The vector addon's relay
sends to it, and each team named in `teamViews` gets a HyperDX of its own that shows its own namespace's logs alone.
It runs on the [clickhouse](../clickhouse/) and [mongodb](../mongodb/) addons' operators. The chart installs with the
built-in `helmchart` component, or through Flux or Argo CD.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable clickstack 'teamViews.team-a.frontendURL=https://logs.team-a.example.com'
```

ClickStack's passwords live in the Secret `clickstack-credentials` in `vela-system`, made with random values when
missing. The [docs](docs/index.md) cover the passwords, sending logs from the vector addon, team views and sizing.
