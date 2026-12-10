# ClickHouse

Installs [ClickHouse's operator](https://clickhouse.com/docs/clickhouse-operator/overview), and gives Applications the
`clickhouse/v1alpha1/cluster` component: a ClickHouse cluster of their own, with its Keeper, the password read from a
Secret. The [clickstack addon](../clickstack/) runs on it too. The chart installs with the built-in `helmchart`
component, or through Flux or Argo CD.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable clickhouse
```

The [docs](docs/index.md) cover the component; [Upgrading from 1.x](docs/upgrading.md) covers the move from the
Altinity operator, which an upgrade leaves running.
