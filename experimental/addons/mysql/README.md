# MySQL (experimental)

Installs the [Percona Operator for MySQL](https://docs.percona.com/percona-operator-for-mysql/ps/), which runs MySQL 8.4
(Percona Server) on Kubernetes with MySQL's own group replication: a primary, two standbys that take over when it's lost,
and one address in front of them. The operator goes on the hub, or on the clusters `clusters` names, and runs MySQL only in
the namespaces `namespaces` lists.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm \
  --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable mysql                                 # operator 1.3.0, databases in namespace mysql
vela addon enable mysql namespaces='{mysql,payments}'   # databases in namespaces of your own as well
vela addon enable mysql chartInstall=false              # the definitions and deletion protection alone
```

| Definition | Type | What it is |
| --- | --- | --- |
| `mysql/v1alpha1/cluster` | Component | A MySQL cluster behind one Service, with users, databases and scheduled backups |
| `mysql/v1alpha1/backup` | Workflow step | A backup now, to the cluster's bucket, waiting until it's stored |
| `mysql/v1alpha1/restore` | Workflow step | The cluster put back to a backup, in place |
| `mysql/v1alpha1/connection` | Source | How to reach a cluster: host, ports, each user's Secret, readiness |

A restore brings back the last backup: there is no point-in-time recovery, so what was written since is lost.

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. Passwords are made in the cluster, a Secret per user, and never
pass through an Application. Disabling waits until every MySQL cluster is gone.

For data that needs sharding, use the `vitess` addon. Moving from the `mysql-operator` addon?
`docs/moving-from-mysql-operator.md` moves its data with `mysqldump`.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/mysql/guide.
