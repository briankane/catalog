---
title: VelaUX
---

The velaux addon installs [VelaUX](https://github.com/kubevela/velaux), the KubeVela UI, on the hub: projects,
applications, environments, addons, definitions and the delivery workflow, in a browser, with each person signed in
as themselves. From 2.0.0 it installs VelaUX's own Helm chart, so the same VelaUX can be installed by the vela
installer, Flux or Argo CD, and every chart upgrade is a plain upgrade.

> The addon needs the `velaux` chart published at https://kubevela.github.io/charts, which happens with the VelaUX
> v1.12.0 release. Until then `vela addon enable velaux` from the experimental registry fails to find the chart.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable velaux
```

This installs VelaUX `1.12.0` into `vela-system` on the hub only, never on a runtime cluster, with its records kept as
ConfigMaps in the `kubevela` namespace. Check it is running:

```shell
vela status addon-velaux -n vela-system
```

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. On KubeVela 1.10 or 1.11, stay on the released
velaux addon (1.x), which runs VelaUX 1.12 too.

VelaUX is never installed from VelaUX: the first one comes from the CLI, from an `addon` component in a platform
Application, or from the chart itself. An upgrade clicked in VelaUX runs in KubeVela's controller, so it finishes while
VelaUX restarts and the page reconnects.

## Sign in

The addon makes the first admin for you. Unless you name a Secret of your own, it generates `velaux-admin` in
`vela-system`, with the user `admin` and a random password, before VelaUX first starts. Read the password with:

```shell
kubectl get secret velaux-admin -n vela-system -o jsonpath='{.data.password}' | base64 -d
```

Nobody can claim the admin from the setup page, so a VelaUX reachable from outside the cluster isn't anyone's who gets
there first. To reach it from your machine:

```shell
kubectl port-forward -n vela-system svc/velaux-server 8000:8000
```

Then open http://127.0.0.1:8000. [Signing in](/addons/catalog/velaux/sign-in) covers your own admin Secret, Dex and
single sign-on.

## Exposure

VelaUX's Service is `ClusterIP` unless `serviceType` says otherwise. `domain` adds an Ingress of the class
`gatewayDriver` (`nginx` or `traefik`), served over https from the TLS Secret `secretName` in `vela-system`:

```shell
kubectl create secret tls velaux-tls -n vela-system --cert=tls.crt --key=tls.key
vela addon enable velaux domain=velaux.example.com secretName=velaux-tls
```

## A database

By default VelaUX keeps its records in the cluster. For MongoDB or PostgreSQL, put the connection URL in a Secret in
`vela-system` and name it in `dbURLSecret`. VelaUX reads the URL from its pod's environment, so the password never
reaches the Application, its revisions or the pod's command line:

```shell
kubectl create secret generic velaux-db -n vela-system --from-literal=url='mongodb://velaux:password@mongodb.db:27017'
vela addon enable velaux dbType=mongodb database=velaux dbURLSecret.name=velaux-db
```

The 1.x addon's `dbURL` still works for an upgraded install, but it writes the password into the Application and
everything KubeVela records about it: move it into a Secret. VelaUX 1.12 doesn't start with `mysql`, so the addon
refuses it.

## What VelaUX may do

With `enableImpersonation` (the default from 2.0.0) VelaUX acts as each signed-in user, so their own Kubernetes RBAC
decides what they see and change. Say it plainly, though: VelaUX's ServiceAccount may impersonate **any** user and
group, which is cluster-admin in effect. It narrows what VelaUX does by accident, not what someone who takes over
VelaUX's pod could do. Treat the pod, and anyone who can exec into `vela-system`, as cluster-admin.

`enableImpersonation=false` runs every request as the ServiceAccount itself, bound to cluster-admin, as the 1.x addon
did by default.

## Install with Flux or Argo CD

`installWith` picks what installs the chart: `vela` (the default), `flux` (a HelmRelease, with the fluxcd addon 4.0.0
or later) or `argo` (an Argo CD Application, with the argocd addon 1.0.0 or later). Switching on a running addon hands
the release to the new installer in place, so VelaUX keeps serving. Make the switch from the CLI rather than from
VelaUX's own addon page: the page can drop for a moment while the release changes hands.

If VelaUX is already installed some other way, see [What happens to a VelaUX already running](/addons/catalog/velaux/already-running).

## Overrides

`values` passes any of the chart's values straight through, over what the parameters set, such as `podLabels` or
`image.tag`. The chart's values are described in its
[values.yaml](https://github.com/kubevela/velaux/blob/v1.12.0/charts/velaux/values.yaml). The addon refuses
`values.mode`, as the Global Portal is the velaux-portal addon, and `values.enableImpersonation: false`, which would
bind VelaUX to cluster-admin without the parameter saying so.

## Upgrading

An upgrade from the 1.x addon takes its VelaUX over in place, records and all. See
[Upgrading](/addons/catalog/velaux/upgrading).

## Disabling

```shell
vela addon disable velaux
```

This removes VelaUX and its RBAC. It leaves the datastore namespace (`kubevela`, or the one `database` names) with
VelaUX's records, the `velaux-admin` Secret, and the Secrets VelaUX made itself: its token signing key
(`velaux-token-signing-key-*`), `dex-config` once Dex is set up, and `velaux-server-tls` with `serviceTLS`. Enabling
the addon again picks them all up. To clear them:

```shell
kubectl delete namespace kubevela
kubectl delete secret -n vela-system velaux-admin dex-config velaux-server-tls --ignore-not-found
kubectl get secret -n vela-system -o name | grep velaux-token-signing-key | xargs kubectl delete -n vela-system
```

Disable it from the CLI. VelaUX's addon page can't stop you disabling VelaUX from inside VelaUX, and the page goes away
the moment you do.
