# velaux-portal

The VelaUX Global Portal: one sign-in and one view over many KubeVela hubs. Each hub runs its own VelaUX from the `velaux` addon, and joins the portal with that addon's `portal` parameter.

The portal runs the same VelaUX image as a hub, in portal mode. It reads nothing from KubeVela: its ServiceAccount may read ConfigMaps and the `dex-config` Secret in `vela-system`, hold the Lease that picks the replica polling release watches, and keep its records and Secrets (hub keys, its signing key, users' sign-ins) in its datastore namespace, `velaux-portal` by default.

## Install

```shell
vela addon enable velaux-portal
```

With single sign-on, set where users reach it:

```shell
vela addon enable velaux-portal sso=true publicURL=https://portal.example.com
```

Then open it, set up the admin, and make a join token for each hub on the Manage Hubs page:

```shell
vela port-forward -n vela-system addon-velaux-portal 8000:8000
```

## Rollouts

Rollouts is experimental and off unless `enableRollouts=true` is set here. An admin then switches it on in Platform settings. A hub only takes the installs a rollout makes when its `velaux` addon has `enableRollouts=true` too.

## A hub and the portal on one cluster

Their Kubernetes objects are named apart, and each keeps its group mappings and branding in ConfigMaps of its own (`velaux-rbac-cm` and `velaux-configuration` for the hub, `velaux-portal-rbac-cm` and `velaux-portal-configuration` for the portal), but both read `dex-config` in `vela-system`, so they would share sign-in. Run the portal on a cluster of its own.
