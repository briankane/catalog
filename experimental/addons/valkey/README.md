# Valkey (experimental)

Installs hyperspike's [valkey-operator](https://github.com/hyperspike/valkey-operator), which runs
[Valkey](https://valkey.io/), the BSD-licensed fork of Redis, on Kubernetes: standalone servers and sharded Valkey
Clusters, with generated passwords, ACL users, TLS and backups to any S3-compatible store. The operator goes on the
hub, or on the clusters `clusters` names, and runs Valkeys only in the namespaces `namespaces` lists.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm \
  --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable valkey                                  # operator 0.5.4, Valkeys in namespace valkey
vela addon enable valkey namespaces='{valkey,payments}'   # Valkeys in namespaces of your own as well
vela addon enable valkey chartInstall=false               # the definitions alone
```

| Definition | Type | What it is |
| --- | --- | --- |
| `valkey/v1alpha1/cluster` | Component | A Valkey, standalone or sharded: a Service on 6379, a password, a NetworkPolicy, volumes if persistent |
| `valkey/v1alpha1/user` | Component | An ACL user of a Valkey, with only the keys and commands it's granted |
| `valkey/v1alpha1/backup` | Workflow step | A backup now, to a bucket, waiting until it's stored |
| `valkey/v1alpha1/scheduled-backup` | Trait | Backups of a Valkey on a schedule |
| `valkey/v1alpha1/connection` | Source | How to reach a Valkey: host, port, mode, the password's Secret, TLS, readiness |

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. No definition holds a password: each names a Secret, or
lets the operator generate one. Disabling waits until every Valkey and ValkeyUser is gone.

Moving from the `redis-operator` addon? `docs/moving-from-redis-operator.md` moves a RedisFailover's data across by
replication, then retires the old addon safely.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/valkey/guide.
