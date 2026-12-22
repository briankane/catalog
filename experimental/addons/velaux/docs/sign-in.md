---
title: Signing in
---

## The first admin

VelaUX makes its first admin, once, at its first start, from a Secret in `vela-system` with the keys `username`,
`password` and `email`. The password takes 8 to 16 characters, with a letter and a number. With that Secret named,
nobody can set up the admin from VelaUX's setup page.

Left to the addon, the Secret is `velaux-admin`, generated before VelaUX starts, with the user `admin` and a random
password:

```shell
kubectl get secret velaux-admin -n vela-system -o jsonpath='{.data.password}' | base64 -d
```

The password is made in a Job inside the cluster and never passes through KubeVela, so it isn't in the addon's
Application, its revisions or its ResourceTracker. The Job may read `velaux-admin` alone; it may also create Secrets in
`vela-system`, as Kubernetes RBAC can't narrow a create to a name, though it can read none it creates. A
`velaux-admin` already there is left as it is, so you can make it yourself ahead of the addon, by hand or by GitOps.

Or name a Secret of your own, made before you enable the addon:

```shell
kubectl create secret generic first-admin -n vela-system \
  --from-literal=username=platform --from-literal=password='<8 to 16, a letter and a number>' \
  --from-literal=email=platform@example.com
vela addon enable velaux initAdminSecret=first-admin
```

VelaUX reads the Secret only while it has no users. A VelaUX that already has them, such as one upgraded from the 1.x
addon, keeps its admin and ignores the Secret: the generated `velaux-admin` is then not anyone's password, so sign in
as before. If the Secret is wrong (a short password, a bad email), VelaUX logs why and starts with no admin; fix the
Secret and restart VelaUX:

```shell
kubectl logs -n vela-system deploy/velaux-server | grep 'first admin'
kubectl rollout restart -n vela-system deploy/velaux-server
```

The Secret stays when the addon is disabled, as the admin it made stays in VelaUX's kept records.

## Dex and single sign-on

The [dex](/addons/catalog/dex/) addon runs Dex for VelaUX, which writes Dex's config into the `dex-config` Secret. It
depends on velaux, so enable velaux first, then dex, then point VelaUX at it:

```shell
vela addon enable dex
vela config create okta --template dex-connector --namespace vela-system ...
vela addon upgrade velaux sso=true publicURL=https://velaux.example.com
```

`publicURL` is where users reach VelaUX: Dex's issuer and callback are built from it. VelaUX's server reads Dex's
discovery document from that address too, so it must resolve from inside the cluster as well as from browsers; a
port-forward to `localhost` won't do. `sso=true` applies single sign-on
at every start and locks it in Platform settings; `disablePasswordLogin=true` then removes password sign-in, the
admin Secret's included. `platformRoles` gives the members of an identity provider group VelaUX's platform roles,
kept in step at each sign-in:

```shell
vela addon upgrade velaux sso=true publicURL=https://velaux.example.com 'platformRoles.platform-admins[0]=admin'
```

`dexServer` and `dexConfigSecret` are for a Dex that isn't the dex addon's.
