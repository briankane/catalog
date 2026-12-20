---
title: Failover
---

A Valkey Cluster keeps going when a node is lost: each shard's primary has replicas (`replicas`, one by default), and
when a primary stops answering, its replicas elect one of themselves in its place, as Valkey Cluster always does.
That election needs the other primaries to agree, and it promotes only a replica that has kept up. The operator steps
in only where Valkey can't: when a primary's volume is lost and no election promotes a replica (too few primaries left
to vote, say), the primary comes back as a new, empty node, its old identity gone, and its slots go unserved. Then the
operator promotes the replica with the most data with `CLUSTER FAILOVER TAKEOVER`, which needs nobody's agreement.

A takeover can lose writes. If the old primary was still taking writes on the far side of a partition, whatever it
acknowledged after the split goes when it rejoins as a replica. So who approves one depends on what the data is
worth:

| `persistence` | `failover` default | What happens |
| --- | --- | --- |
| `none` (a cache) | `automatic` | The operator takes over at once, from the replica with the most data. A cache refills itself |
| `rdb`, `aof`, `rdb+aof` | `manual` | The Valkey waits, `Degraded`, until someone approves the takeover |

`failover` sets it either way. A standalone server has no replicas, so `failover` is refused there: a restarted
standalone comes back with what its volume holds, or empty as a cache.

## Approving a takeover

A Valkey waiting for one says so in its status:

```shell
vela status sessions -n valkey
```

```console
sessions  valkey/v1alpha1/cluster  Waiting for a manual takeover: <what the operator found>. Approve it with
kubectl -n valkey annotate valkey sessions hyperspike.io/approve-takeover=<node IDs>, or see the failover guide
```

Before approving, make sure the old primary is really gone, not on the far side of a partition: its pod has been
replaced, or its node is down for good. The node IDs to approve are the vanished primaries' IDs, which the surviving
nodes still list as failed:

```shell
kubectl -n valkey exec sessions-0 -- valkey-cli cluster nodes | grep fail
```

The first field of each line is a node ID. Approve them, comma separated:

```shell
kubectl -n valkey annotate valkey sessions hyperspike.io/approve-takeover=<node ID>[,<node ID>]
```

The operator then promotes, for each, the replica with the highest replication offset, forgets the old ID, and the
Valkey goes back to `Ready`. The annotation can stay: it only ever approves the IDs it names.

## When a takeover never happens

The operator promotes nothing while any node it expects is unreachable, or fails to answer `INFO` and
`CLUSTER NODES`: a partition between the operator and the Valkey stops it rather than splitting a shard. A Valkey
whose status stays `Degraded` with another reason is waiting on that; `kubectl -n valkey describe valkey sessions`
names the node.
