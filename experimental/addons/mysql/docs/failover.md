---
title: Failover and recovery
---

A cluster keeps every write on all of its members. A write is acknowledged once a majority has received it, so what an
application was told is stored survives the loss of the primary.

| What is lost | What happens | What to do |
| --- | --- | --- |
| The primary | The others elect a standby within seconds, and the proxies send writes to it. Open connections drop, so the application must reconnect | Nothing |
| A standby | Nothing an application sees, but for reads on 3307 that were on it | Nothing |
| A member's volume | The member comes back empty and copies the data from another | Nothing |
| Two of three members | The last one can't tell a lost majority from a split network, so it stops taking writes | Bring one back. If neither can come back, [restore a backup](/addons/catalog/mysql/guide#restoring) |
| Every member at once | The pods come back, and the operator restarts the cluster from the member with the most data, once all of them are ready | Wait: it takes minutes. If it doesn't finish, see below |
| The operator | The cluster serves and fails over as before. No scheduled backups, new users or recovery of a full outage until it's back | Bring the operator back |

An application should retry a failed transaction, on a new connection. A connection pool that keeps a dead connection open
sees errors long after the failover is over.

## When every member has stopped

A node pool replaced in one go, or a power cut, stops every member at once. The component's status then says
`Every member stopped at once, and the operator is recovering the cluster`. The operator waits until every member's pod is ready before it starts, so one
that can't be scheduled holds the rest up:

```shell
kubectl -n mysql get pods -l app.kubernetes.io/instance=shop-db
```

When the pods are all ready and the status doesn't change, the operator's log says why:

```shell
kubectl -n mysql-system logs deploy/mysql-operator | grep "failed to reboot"
```

`The following tables do not have a Primary Key` means just that. The component's own settings stop such a table being made, so
it came from a session or a `configuration` that turned them off. On each member, add a key to each table it names, outside
replication:

```shell
kubectl -n mysql exec -it shop-db-mysql-0 -c mysql -- sh -c 'mysql -uroot -p"$(cat /etc/mysql/mysql-users-secret/root)"'
```

```sql
SET GLOBAL super_read_only = 0;
SET sql_log_bin = 0;
ALTER TABLE shop.events ADD COLUMN id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY FIRST;
SET GLOBAL super_read_only = 1;
```

The operator tries again every few seconds, and finishes by itself.

Percona's [crash recovery guide](https://docs.percona.com/percona-operator-for-mysql/ps/crash-recovery.html) covers
recovering a cluster by hand.
