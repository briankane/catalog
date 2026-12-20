# dragonfly

Installs [Dragonfly](https://d7y.io/), the CNCF project that spreads container images and files across a cluster's
nodes peer to peer, from its chart `1.11.3` (Dragonfly 2.5, client 1.5). Each layer leaves its registry once per
cluster: after that, nodes fetch it from each other. Not to be confused with DragonflyDB, the Redis-compatible store.

By default the addon runs the manager too, with its console and the open API that preheats images and files, on a
PostgreSQL cluster from the cloudnative-pg addon and a Valkey from the valkey addon. The `dragonfly/v1alpha1`
definitions use it: the `preheat` workflow step and the `preheat-images` trait fetch images onto the seed peers before
a rollout needs them. `mode=p2p` runs the peer network alone.

It needs KubeVela 1.12 or later, Kubernetes 1.33 or later, and nodes on containerd.

## Install

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable dragonfly
```

Pulls from docker.io, ghcr.io, registry.k8s.io and quay.io go through Dragonfly, through a `hosts.toml` for each under
containerd's registry config path; containerd is never restarted unless `restartRuntime=true`. On k3s, set
`containerdConfig=/var/lib/rancher/k3s/agent/etc/containerd/config.toml`.

## Disable

```shell
vela addon disable dragonfly
```

Refused while an Application uses the preheat step or trait. The manager's database, its cache and the generated
Secrets go with it, and the nodes' `hosts.toml` files are left behind, sending pulls straight to the registries again
once the client has gone. See the [guide](https://kubevela.io/addons/catalog/dragonfly/guide) for the details.
