---
title: The nodes
---

Dragonfly serves a pull only if the node's container runtime sends it to the client on that node. The client runs on
every node on the host's network, with its proxy on `127.0.0.1:4001`, so nothing off the node can use it. What points
the runtime at it is containerd's registry host configuration: a `hosts.toml` per registry, under the directory
containerd's `config.toml` names as its registry `config_path`.

## What the addon writes

An init container of the client, `dfinit`, writes one file per registry listed and touches nothing else:

```toml
# <config_path>/ghcr.io/hosts.toml
server = "https://ghcr.io"

[host."http://127.0.0.1:4001"]
capabilities = ["pull", "resolve"]

[host."http://127.0.0.1:4001".header]
X-Dragonfly-Registry = "https://ghcr.io"
```

containerd reads it at the next pull, so no restart: it tries the client first, and the registry named in `server` if
the client doesn't answer. A node keeps pulling while its client restarts, or after the addon has gone.

`config.toml` itself is mounted read-only into the init container. On a node whose `config.toml` names no
`config_path`, the init container can't do its job without changing it, so it stops and says so, and the node is left
as it is: its client waits in the init container, the check after the deploy names the node, and its log says why:

```shell
kubectl -n dragonfly-system logs <client pod> -c dfinit
```

## Which registries

`registries` lists them, `docker.io`, `ghcr.io`, `registry.k8s.io` and `quay.io` by default:

```shell
vela addon enable dragonfly registries='{docker.io,ghcr.io,registry.example.com}'
```

`allRegistries=true` adds containerd's catch-all, `_default`, so every registry's pulls go through Dragonfly. The client
passes on the credentials the kubelet sends with a pull, from the pod's `imagePullSecrets`, so a private registry
works through it as it does without it.

## Where containerd's config is

`containerdConfig` is the path of `config.toml` on the nodes, `/etc/containerd/config.toml` by default. k3s and RKE2
write their own, with a `config_path` already set:

| Distribution | `containerdConfig` |
| --- | --- |
| kubeadm, EKS, GKE, AKS and most others | `/etc/containerd/config.toml` (the default) |
| k3s, k3d | `/var/lib/rancher/k3s/agent/etc/containerd/config.toml` |
| RKE2 | `/var/lib/rancher/rke2/agent/etc/containerd/config.toml` |

```shell
vela addon enable dragonfly containerdConfig=/var/lib/rancher/k3s/agent/etc/containerd/config.toml
```

k3s writes `hosts.toml` files of its own, for the registries its `registries.yaml` names, when it starts.

## Restarting the runtime

On nodes whose `config.toml` has no `config_path`, `restartRuntime=true` lets Dragonfly's own `dfinit` set one,
`/etc/containerd/certs.d`, and then restart containerd through systemd on the node. A restart stops every container's
runtime on the node for a moment (the containers themselves keep running), on every node at once as the DaemonSet
rolls out, so it is off by default: setting `config_path` once in your node image is the better fix.

## Leaving the nodes alone

`runtime=none` installs the peer network and leaves the runtime to you: point it at `http://127.0.0.1:4001` with a
`X-Dragonfly-Registry` header naming the registry, as above, through whatever manages your nodes. On k3s, that is a
mirror in `registries.yaml`.

## The client's access

The client runs privileged, on the host's network, PID and IPC namespaces, as Dragonfly's chart runs it, so
`dragonfly-system` is labelled with the `privileged` Pod Security level. Nothing else runs there.
