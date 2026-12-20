---
title: Moving from redis-operator
---

The catalog's `redis-operator` addon runs Spotahome's redis-operator, whose project was archived in 2023 and takes no
fixes. This guide moves a RedisFailover's data into a standalone Valkey, switches its clients, and then retires the
old addon without losing anything. Valkey forked from Redis 7.2.4 and loads what Redis 7.2 and earlier write, so a
Valkey can replicate from a RedisFailover's Redis (Spotahome's default is `redis:6.2.6-alpine`) and take over from
it with no downtime beyond the switch of clients.

The move uses Valkey's own replication: the new Valkey becomes a replica of the old master, catches up, and is then
promoted. Nothing is copied by hand and nothing is exported.

:::caution
Don't disable `redis-operator` until every RedisFailover is gone: its disable deletes the `RedisFailover` CRD, which
deletes every RedisFailover, and with `keepAfterDeletion: false` (the default) their volumes. And if a RedisFailover's
password was set through the old definition's `password` property, it sits in the Application, its revisions and
KubeVela's records: treat it as known, and change it at the end of the move.
:::

## Before you start

- The RedisFailover is already running. The addon's operator, Spotahome's v1.1.0, can't create a RedisFailover on
  Kubernetes 1.25 or later, where the PodDisruptionBudget API it writes is gone, so a new one never starts and an
  old one is no longer reconciled. Its Redis pods still serve, which is all the move needs.

- The `valkey` addon is enabled, and works in the namespace the new Valkey will run in.
- The RedisFailover runs Redis 7.2 or earlier. A Redis 7.4 or later writes an RDB that Valkey may not load: move
  through an export instead.
- The new Valkey is standalone. A Valkey Cluster can't replicate from a single master; to land in cluster mode, move
  into a standalone first and then into a cluster through a [backup and restore](/addons/catalog/valkey/#backups),
  or copy the keys with a tool such as RIOT.

In the steps, the RedisFailover is `cache` in namespace `redis`, and the new Valkey is `cache` in namespace `valkey`.

## 1. A Valkey with the old password

Make a Secret holding the RedisFailover's password, by hand, in the Valkey's namespace. Copy it from the Secret the
RedisFailover reads (`auth.secretPath`), so it never passes through a terminal or an Application:

```shell
kubectl -n redis get secret <the RedisFailover's auth Secret> -o json \
  | jq '{apiVersion, kind, type, data: {password: .data.password}, metadata: {name: "cache-password", namespace: "valkey"}}' \
  | kubectl apply -f -
```

Then the Valkey, with persistence if the RedisFailover had it, a memory limit at least as large as the old one, and
`replica-priority 0`, which keeps the RedisFailover's Sentinels from ever promoting it:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: cache
  namespace: valkey
spec:
  components:
    - name: cache
      type: valkey/v1alpha1/cluster
      properties:
        persistence: rdb
        keepVolumes: true
        auth:
          secret: cache-password
        config: |
          replica-priority 0
```

Wait for it to be ready:

```shell
vela status cache -n valkey
```

## 2. Replicate from the old master

Ask the RedisFailover's Sentinels which pod is its master:

```shell
kubectl -n redis exec deploy/rfs-cache -- redis-cli -p 26379 sentinel get-master-addr-by-name mymaster
```

Then make the Valkey a replica of it. The operator gives each Valkey pod its password as `REDISCLI_AUTH`, so
`valkey-cli` there signs in by itself. A Valkey signs in to its master as the operator's `_replication` user, which
the old Redis doesn't have, so clear `masteruser` and have it sign in with its own password, which is the master's
too:

```shell
kubectl -n valkey exec cache-0 -- valkey-cli config set masteruser ""
kubectl -n valkey exec cache-0 -- sh -c 'valkey-cli config set masterauth "$VALKEY_PASSWORD"'
kubectl -n valkey exec cache-0 -- valkey-cli replicaof <master IP> 6379
```

The Valkey's NetworkPolicy governs who connects to it, not where it connects, so it reaches the old master in
`redis` as it is. Wait until the replica has caught up:

```shell
kubectl -n valkey exec cache-0 -- valkey-cli info replication | grep -E 'master_link_status|master_sync_in_progress'
```

`master_link_status:up` with `master_sync_in_progress:0` means every key has arrived, and every write to the master
from now on follows within moments. Compare the key counts:

```shell
kubectl -n redis exec rfr-cache-0 -- sh -c 'redis-cli -a "$REDIS_PASSWORD" --no-auth-warning dbsize'
kubectl -n valkey exec cache-0 -- valkey-cli dbsize
```

:::note Sentinel sees the new replica
Spotahome's Sentinels learn of every replica from the master, so they list the Valkey among the RedisFailover's
replicas while it replicates. `replica-priority 0` keeps them from promoting it, but a failover of the RedisFailover
during the move points the Valkey at the new master. Check `info replication` again before step 3, and avoid
restarting the old Redis pods until the move is done.
:::

## 3. Switch the clients

Point each client at `cache.valkey.svc:6379`, with the same password. A replica refuses writes, so either stop the
writers for the moment it takes, or switch the readers first. Then promote the Valkey:

```shell
kubectl -n valkey exec cache-0 -- valkey-cli replicaof no one
```

From here the Valkey takes the writes and the RedisFailover is a copy that no longer changes. The `masteruser` and
`masterauth` set in step 2 last until the pod restarts, when the operator's own come back; a standalone server never
uses them. Clients still pointed
at the RedisFailover's Sentinels get the old master: switch them before the promotion, or they write where nobody
reads.

## 4. Retire the RedisFailover, then the addon

When no client is left on it, delete the RedisFailover's Application, which deletes the RedisFailover and, unless
`keepAfterDeletion` is set, its volumes. Only once every RedisFailover is gone, disable the old addons:

```shell
kubectl get redisfailovers -A        # must list nothing
vela addon disable redis-operator
vela addon disable redis-exporter    # the Valkey's own exporter replaces it: set monitoring on the cluster
```

Then change the password, since the old one may sit in the old Application's records: write a new one into
`cache-password`, and restart the clients with it. The operator applies a changed Secret to the Valkey itself.
