# Vitess (experimental)

Installs [vitess-operator](https://github.com/planetscale/vitess-operator), which runs [Vitess](https://vitess.io/)
on Kubernetes: sharded, MySQL-compatible databases with online schema changes, resharding and backups. The operator
goes on the hub, or on the clusters `clusters` names, and runs Vitess clusters only in the namespaces `namespaces`
lists.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm \
  --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable vitess                                  # operator 2.17.2: Vitess 24 and 23, in namespace vitess
vela addon enable vitess namespaces='{payments,orders}'   # clusters in namespaces of your own
vela addon enable vitess installOperator=false            # the definitions alone
```

Vitess's images are amd64 only.

| Definition | Type | What it is |
| --- | --- | --- |
| `vitess/v1alpha1/cluster` | Component | A Vitess cluster: keyspaces behind vtgate, a stable MySQL Service, NetworkPolicies, backups |
| `vitess/v1alpha1/keyspace` | Trait | A keyspace of a cluster, set by a team of its own |
| `vitess/v1alpha1/schema` | Workflow step | DDL as online schema changes, and a keyspace's VSchema |
| `vitess/v1alpha1/vreplication` | Workflow step | One phase of a MoveTables or Reshard workflow |
| `vitess/v1alpha1/backup` | Workflow step | A backup now, of a keyspace or the whole cluster |
| `vitess/v1alpha1/connection` | Source | How to reach a cluster: host, port, keyspaces, users Secret, readiness |

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. Clusters are protected from deletion until
`deletionProtection` is turned off, and disabling waits until every Vitess cluster is gone.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/vitess/guide.
