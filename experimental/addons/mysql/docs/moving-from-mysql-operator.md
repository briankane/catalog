---
title: Moving from mysql-operator
---

The catalog's old `mysql-operator` addon installs Bitpoke's operator 0.6.2, which no longer runs on current Kubernetes: it
needs an API that Kubernetes 1.25 removed. Its databases are MySQL 5.7, whose data files MySQL 8.4 can't open. So there's no
upgrade: the data moves in a dump, into a new cluster beside the old one.

**The application is stopped from the start of the dump until it points at the new cluster.** Try the move on a copy first
to see how long that is.

:::caution
The old addon's `mysql-cluster` component put its passwords in the Application, with well-known defaults. Treat them all as
known to anyone, and don't reuse them: the new cluster makes its own.
:::

The two addons share no names, namespaces or CRDs, so both can be installed. The names below are the old addon's defaults:
a cluster `old` in namespace `default`, whose application uses the database `userdb`.

## 1. Make the new cluster

[Enable the mysql addon](/addons/catalog/mysql/guide#install), and deploy a cluster with a user for the application's
database:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: userdb
  namespace: mysql
spec:
  components:
    - name: userdb
      type: mysql/v1alpha1/cluster
      properties:
        storage:
          size: 10Gi
        configuration: |
          log_bin_trust_function_creators=ON
        users:
          - name: app
            databases:
              - userdb
```

`log_bin_trust_function_creators` lets the application's user create triggers and stored functions, which MySQL otherwise
keeps to administrators while binary logging is on. The risk it guards against is statement-based replication, which these
clusters never use. Leave the line out if the database has neither.

## 2. Check what won't move

MySQL 8.4 dropped things 5.7 allowed. List tables with no primary key, which get a hidden one, and tables outside InnoDB, which are refused:

```shell
kubectl -n default exec -i old-mysql-0 -c mysql -- sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" -t' <<'EOF'
SELECT table_schema, table_name, engine FROM information_schema.tables
 WHERE table_type = 'BASE TABLE' AND engine <> 'InnoDB'
   AND table_schema NOT IN ('mysql', 'sys', 'information_schema', 'performance_schema');
EOF
```

Convert each table it lists: `ALTER TABLE <table> ENGINE=InnoDB`.

## 3. Stop the application, and dump

Scale the application to zero, so nothing is written after the dump. Then dump its database, and only its database: never
`mysql`, whose users and passwords belong to the old server.

```shell
kubectl -n default exec old-mysql-0 -c mysql -- sh -c \
  'mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" --single-transaction --set-gtid-purged=OFF --no-tablespaces \
     --default-character-set=utf8mb4 --triggers --databases userdb' |
  sed -E 's/DEFINER=`[^`]*`@`[^`]*`//g' > userdb.sql
tail -1 userdb.sql
```

The last line reads `-- Dump completed`. Without it, the dump is cut short. Add `--routines` where the database has stored
procedures or functions.

Three things in there matter:

- `--set-gtid-purged=OFF` leaves out a line only an administrator may run, where the load would stop.
- `--default-character-set=utf8mb4` keeps every character: MySQL 5.7's own default loses those of four bytes, such as emoji.
- The `sed` takes the old server's users off triggers and views, which then belong to the user who loads them.

## 4. Load it

As the new user, whose password goes through a pipe, not the command line:

```shell
kubectl -n mysql cp -c mysql userdb.sql userdb-mysql-0:/tmp/userdb.sql
kubectl -n mysql get secret userdb-app -o go-template='{{.data.password | base64decode}}{{"\n"}}' |
  kubectl -n mysql exec -i userdb-mysql-0 -c mysql -- sh -c \
    'read -r MYSQL_PWD; export MYSQL_PWD; mysql -h userdb-haproxy -u app </tmp/userdb.sql && rm /tmp/userdb.sql'
```

## 5. Compare

Count the rows of every table on both sides, and compare:

```shell
count='SELECT CONCAT("SELECT """, table_name, """, COUNT(*) FROM `", table_schema, "`.`", table_name, "`;") FROM information_schema.tables WHERE table_schema = "userdb" AND table_type = "BASE TABLE" ORDER BY table_name'

kubectl -n default exec old-mysql-0 -c mysql -- env Q="$count" sh -c \
  'export MYSQL_PWD="$MYSQL_ROOT_PASSWORD"; mysql -uroot -N -e "$Q" | mysql -uroot -N' > old.txt

kubectl -n mysql get secret userdb-app -o go-template='{{.data.password | base64decode}}{{"\n"}}' |
  kubectl -n mysql exec -i userdb-mysql-0 -c mysql -- env Q="$count" sh -c \
    'read -r MYSQL_PWD; export MYSQL_PWD; mysql -h userdb-haproxy -u app -N -e "$Q" | mysql -h userdb-haproxy -u app -N' > new.txt

diff old.txt new.txt && echo same
```

## 6. Switch the application

Point it at `userdb-haproxy.mysql.svc`, port 3306, user `app`, with the password from the Secret `userdb-app`, and start it
again. Its `uri` key holds the whole connection string. Three things in MySQL 8.4 catch old clients:

- It signs users in with `caching_sha2_password`. A client from the 5.7 days may need a newer driver.
- `utf8mb4_0900_ai_ci` is the default collation of new tables. Moved tables keep the ones they had.
- `ONLY_FULL_GROUP_BY` and strict mode are on, as they were by default in 5.7.

## 7. Retire the old one

Once you're sure, and have a [backup](/addons/catalog/mysql/guide#backups) of the new cluster:

1. Delete the Application that made the old cluster.
2. `vela addon disable mysql-operator`.
3. Delete what it leaves: the PersistentVolume `mysql-pv` keeps its data in `/data/mysql` on the node.
4. Delete `userdb.sql`, which holds the whole database.
