---
title: Dragonfly
---

The dragonfly addon installs [Dragonfly](https://d7y.io/), the CNCF graduated project that spreads container images
and files across a cluster's nodes peer to peer. When a hundred nodes start the same image, the registry serves each
layer once, to a seed peer, and the nodes fetch it from each other after that, in pieces, from whichever peer has them.
It isn't DragonflyDB, the Redis-compatible store, which shares the name and nothing else.

A scheduler tells each peer which others hold the pieces it wants. Seed peers fetch from the registry first and keep
what they fetched on a volume. A client, `dfdaemon`, runs on every node as a proxy on `127.0.0.1:4001`: containerd
sends its pulls there for the registries listed, and straight to the registry if the client can't serve them. In
managed mode, the default, the manager runs too, with a console and an open API that preheats images and files onto
the seed peers before anything asks for them.

The definitions are the `v1alpha1` API line of the `dragonfly` crate, so an Application names each one in full, as
`dragonfly/v1alpha1/preheat`; the installed definition is `dragonfly-v1alpha1-preheat`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. They come
with managed mode, since they call the manager.

| Definition | Type | What it does |
| --- | --- | --- |
| `dragonfly/v1alpha1/preheat` | Workflow step | Fetches images or files onto the seed peers, or every node, and waits until they are there |
| `dragonfly/v1alpha1/preheat-images` | Trait | Preheats a component's images before KubeVela applies it |

## Install

The addon is in the catalog's experimental registry, which the first command below adds:

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable dragonfly
```

This enables the cloudnative-pg and valkey addons first, then installs the `dragonfly` chart `1.11.3` (Dragonfly
2.5.5, client 1.5.16), released as `dragonfly` in `dragonfly-system`. Check it's running:

```shell
vela status addon-dragonfly -n vela-system
```

The addon needs KubeVela 1.12 or later, Kubernetes 1.33 or later, and nodes on containerd. `version` takes any 1.x
release of the chart from 1.11.0, exact or a range such as `^1.11.3`. The manager migrates its database forward only,
so an upgrade that goes back, even by a patch, is refused.

### Modes

| `mode` | Runs | Needs |
| --- | --- | --- |
| `managed` (the default) | the peer network, and the manager with its console and open API, so preheating works | the cloudnative-pg and valkey addons, enabled with it |
| `p2p` | the scheduler, the seed peers and a client on each node, and nothing else | nothing |

A p2p install moves to managed by changing `mode`. Managed can't go back to p2p on a running install, as the console's
users, its tokens and the preheat history would go with the database: disable the addon and enable it again.

### The nodes

How each node's pulls reach the client is on [the nodes page](/addons/catalog/dragonfly/nodes): which registries go
through Dragonfly, containerd's config path (k3s keeps it somewhere else), and what `restartRuntime` changes. In
short, the addon writes a `hosts.toml` per registry and never touches containerd's own config or restarts it unless
told to.

### Managed mode's state

The manager keeps its users, tokens and jobs in PostgreSQL and its job queue in Redis's protocol:

| What | Where | Run by |
| --- | --- | --- |
| Database | `dragonfly-db` in `dragonfly-system`, database `manager`, owner `dragonfly` | [CloudNativePG](/addons/catalog/cloudnative-pg/) |
| Cache and queue | `dragonfly-cache` in `valkey`, standalone, no volumes | [valkey-operator](/addons/catalog/valkey/) |

`managed.database` sizes the database: `instances`, `size` and `storageClass`. The Valkey runs in the namespace the
valkey addon's operator works in, `valkey` by default; `managed.cache.namespace` names another one it works in. The
manager checks the database's certificate against CloudNativePG's CA (`sslMode: verify-full`).

### Credentials

None of them passes through the addon. A Job, `dragonfly-secrets-<hash>` in `vela-system`, generates each one once
into a Secret, keeps what is already there, and the Dragonfly processes read them from their environment by reference:

| Secret | Key | Read by |
| --- | --- | --- |
| `dragonfly-system/dragonfly-db-app` | `password` | the manager, written by CloudNativePG |
| `dragonfly-system/dragonfly-cache`, `valkey/dragonfly-cache` | `password` | the manager and the scheduler; the Valkey |
| `dragonfly-system/dragonfly-jwt` | `key` | the manager, signing the console's sessions |
| `dragonfly-system/dragonfly-console` | `password` | the manager, as the console's root password at its first start |
| `dragonfly-system/dragonfly-pat` | `token` | the manager, as the open API's token at its first start |
| `vela-system/dragonfly-preheat` | `authorization` | the preheat step and trait, as `Bearer <token>` |

So no password, key or token is in an Application, its revisions, a ResourceTracker or the chart's ConfigMaps. The
addon refuses any of the chart's password and key values in `values` for that reason, and the chart's own MySQL,
PostgreSQL and Redis. The Secrets are owned by a Role the addon makes in each namespace, and go when the addon does.

### The console

The console is in the cluster only, on the `dragonfly-manager` Service:

```shell
kubectl -n dragonfly-system port-forward svc/dragonfly-manager 8080:8080
kubectl -n dragonfly-system get secret dragonfly-console -o jsonpath='{.data.password}' | base64 -d
```

Sign in at `http://localhost:8080` as `root`. To pick the password yourself, make a Secret in `dragonfly-system` first
and name it with `console.rootPasswordSecret`, 8 to 20 characters. The manager reads it once, when it first creates
its database: change it in the console after that.

The manager's sign-up is open, with no setting to close it: anyone who reaches its REST port can make an account, and
a new account can read every object the manager holds, its peers, clusters and jobs. So the addon keeps it in:

- the Service is `ClusterIP`, and an Ingress or another Service type in `values` is refused;
- a NetworkPolicy, `dragonfly-manager-rest`, lets only pods in `vela-system`, and in namespaces labelled
  `dragonfly.oam.dev/preheat: "true"`, reach the REST port, 8080. Its gRPC port, which the schedulers and peers use,
  stays open in the cluster.

The policy needs a CNI that enforces NetworkPolicies (k3s's does; some clusters' don't), and `kubectl port-forward`
goes around it, as it does for any policy: who may port-forward to `dragonfly-system` may sign up.

### Clusters

The addon installs Dragonfly on the hub by default. `clusters` names the clusters to install it on in its place, each
its own peer network with its own manager, since peers don't share pieces across clusters:

```shell
vela addon enable dragonfly clusters='{local,edge}'
```

The definitions install on the hub, and the preheat step and trait reach the manager of the cluster their Job runs
on.

### The checks

Two Jobs run on each cluster on every install, upgrade and parameter change, from the `ghcr.io/kubevela/addon-migrate`
image (`migration.image` names a mirror's copy). They read, and never write.

- Before anything is applied, a check refuses a cluster where a Dragonfly client, scheduler or manager the addon
  didn't install already runs: two clients on a node would fight over its ports. A plain `helm install` named
  `dragonfly` in `dragonfly-system` is taken over in place. See
  [Already running Dragonfly?](/addons/catalog/dragonfly/already-running).
- After the deploy, a check waits until the scheduler, the seed peers and in managed mode the manager are ready, and
  the client is ready on every node, naming any node whose client is stuck and the command to read why.

A check that refuses keeps retrying, so the addon waits, unhealthy, until what it found is put right.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/dragonfly/parameters) page. Some to
know:

- `scheduler.replicas`, `seedPeers.replicas` and `seedPeers.cacheSize` (20Gi by default) size the peer network.
- `clientCache` sets when each node's client clears its cache, as a percentage of its disk.
- `monitoring=true` makes ServiceMonitors and PrometheusRules, for the prometheus addon.
- `resources`, `nodeTolerations` and `priorityClassName` place the client; `tolerations`, `nodeSelector` and
  `affinity` place the rest.
- `values` is merged over the chart's values, winning over the parameters. It is checked for what it would open: a
  credential, the chart's own databases, the injector webhook, the client's proxy off loopback, or the console outside
  the cluster.

### Nydus

Dragonfly also serves [Nydus](https://nydus.dev/) images, which start before their layers are fetched. That needs the
Nydus snapshotter on every node and images converted to Nydus's format, which the addon doesn't install.

## Preheating

See [Preheating](/addons/catalog/dragonfly/preheat) for the step and the trait.

## Disabling

```shell
vela addon disable dragonfly
```

`vela addon disable` refuses while an Application uses the definitions. Past that, the peer network, the manager, its
database and cache, and the generated Secrets all go; nothing is kept. Each node's `hosts.toml` files stay where
containerd reads them: with the client gone, containerd finds nothing on `127.0.0.1:4001` and pulls from the registry
as before. Delete them by hand to save it the attempt, from the registry config path the nodes page names.

## Already running Dragonfly?

See [Already running Dragonfly?](/addons/catalog/dragonfly/already-running) for how the addon takes on an install it
didn't make.
