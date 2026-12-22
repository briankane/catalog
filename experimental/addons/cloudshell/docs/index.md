---
title: Cloud Shell
---

The cloudshell addon gives VelaUX its Cloud Shell: a terminal in the browser, with the `vela` CLI and `kubectl`,
opened from VelaUX's top bar and signed in as the VelaUX user who opened it. It installs the operator of
[cloudtty](https://github.com/cloudtty/cloudtty), which starts each terminal as a Job of its own in `vela-system`.

> **Read this first: the operator holds a `*` ClusterRole.** cloudtty's chart grants its operator every verb on every
> resource in every API group, cluster-wide, so the operator's ServiceAccount is cluster-admin in all but name. Anyone
> who can run code as that ServiceAccount, or change the operator's Deployment or its job template ConfigMap in
> `vela-system`, can do anything in the cluster. Treat `vela-system` as cluster-admin territory, as you already do for
> KubeVela itself. The addon keeps the chart's RBAC as it is: narrowing it is a change for cloudtty.

The terminals themselves act as their user, not as the operator: each one runs `vela` and `kubectl` with a kubeconfig
VelaUX makes for that user, carrying only the groups their VelaUX projects grant.

## Install

The addon is in the catalog's experimental registry, which the first command below adds. It needs VelaUX, as VelaUX
is what makes the terminals.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable cloudshell
```

This installs cloudtty's chart `0.5.0` into `vela-system`, on the hub only, with the `CloudShell` CRD applied by a Job
of its own. Check it is running:

```shell
vela status addon-cloudshell -n vela-system
```

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. On KubeVela 1.10 or 1.11, stay on the released
cloudshell addon (0.0.x).

## Opening a terminal

In VelaUX, click the terminal icon in the top bar. VelaUX makes a `CloudShell` named `users-<you>` in `vela-system`,
the operator starts a terminal for it, and VelaUX opens it in a drawer, reached through VelaUX itself at
`/view/cloudshell`: the terminal has no Service of its own outside the cluster and needs no Ingress. A terminal lives
for 60 minutes at most, then goes.

## What a terminal can see

VelaUX writes each user's kubeconfig into a ConfigMap, `users-<user>-kubeconfig` in `vela-system`, with the user's
VelaUX token beside it, and the operator mounts it into their terminal. **Anyone who can read ConfigMaps in
`vela-system` can borrow a signed-in user's identity** while that ConfigMap exists. This is VelaUX's, not the addon's:
cloudtty 0.6 and later take the kubeconfig from a Secret instead, and a later version of this addon moves to them once
VelaUX writes one. Until then, grant read on ConfigMaps in `vela-system` to nobody who isn't already trusted with the
users' access.

## The terminal image

Each terminal runs `oamdev/cloudshell:v1.12.0`, with the vela CLI 1.12, `kubectl` and `helm`. `terminalImage` picks
another, as a name and a tag, such as a copy in your own registry, or one with your own tools added:

```shell
vela addon enable cloudshell terminalImage=registry.example.com/platform/cloudshell:v1.12.0
```

`imageRegistry` pulls both the operator's image and the terminal's from a mirror, keeping their paths under it
(`cloudtty/cloudshell-operator`, `oamdev/cloudshell`), and `imagePullSecrets` names the Secrets in `vela-system` to
pull them with. Where clusters can't reach GitHub, `crdsURL` points the CRDs Job at a mirror of cloudtty's repository.

## Versions

`version` is cloudtty's chart version, `0.5.0` unless set. The chart, its operator and the CRD carry the same number,
and the addon installs the three together, so the version is exact. cloudtty 0.6 and later drop the `CloudShell` field
VelaUX writes the kubeconfig through, so the addon refuses them for now.

## Install with Flux or Argo CD

`installWith` picks what installs the chart: `vela` (the default), `flux` (a HelmRelease, with the fluxcd addon 4.0.0
or later) or `argo` (an Argo CD Application, with the argocd addon 1.0.0 or later). Switching on a running addon hands
the release to the new installer in place, and the CRD, applied by its own Job, never moves, so open terminals keep
running. If cloudtty's operator is already installed some other way, see
[Already running cloudshell?](/addons/catalog/cloudshell/already-running).

`values` passes any of the chart's values straight through, over what the parameters set, such as
`featureGates.AllowSecretStoreKubeconfig`.

## Upgrading from 0.0.x

The released addon (0.0.12) installed the same chart as the Helm release `cloudshell-operator`. This version installs
that release too, so the upgrade moves the operator on in place. The old addon rendered the CRD from the chart, so its
Helm release and its Application both hold it, and either would delete it, with every CloudShell, once the chart stops
rendering it. The CRDs Job takes it over first: it marks the CRD `helm.sh/resource-policy: keep` and removes the
Application's ownership labels. Every CloudShell stays, and a terminal open during the upgrade keeps running.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon upgrade experimental/cloudshell
```

An install of 0.0.11 or earlier, through the fluxcd addon, is a Helm release under another name: the addon refuses it
and names `releaseName` to take it over.

## Disabling

```shell
vela addon disable cloudshell
```

This removes the operator and its RBAC. It leaves the `CloudShell` CRD and every user's CloudShell in it, which no
operator then runs; VelaUX's terminal button fails until the addon is enabled again. To clear them:

```shell
kubectl delete cloudshells.cloudshell.cloudtty.io -n vela-system --all
kubectl delete crd cloudshells.cloudshell.cloudtty.io
```
