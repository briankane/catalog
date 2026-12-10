# ClickHouse

Runs [ClickHouse](https://clickhouse.com) on ClickHouse's own operator, for the platform's logs and for Applications'
own clusters. For the logs it installs [ClickStack](https://clickhouse.com/docs/use-cases/observability/clickstack):
ClickHouse stores them and HyperDX searches them. The vector addon's relay sends to it, and each team named in
`teamViews` gets a HyperDX of its own that shows its own namespace's logs alone. For a database of its own, an
Application uses the `clickhouse/v1alpha1/cluster` component. The charts install with the built-in `helmchart`
component, or through Flux or Argo CD.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable clickhouse 'teamViews.team-a.frontendURL=https://logs.team-a.example.com'
```

`logs=false` installs the operators alone, for Applications' own clusters. ClickStack's passwords live in the Secret
`clickstack-credentials` in `vela-system`, made with random values when missing. The [docs](docs/index.md) cover the
passwords, sending logs from the vector addon, team views, the cluster component and sizing;
[Upgrading from 1.x](docs/upgrading.md) covers the move from the Altinity operator.
