# dex

[Dex](https://dexidp.io/) is the OpenID Connect provider VelaUX signs in through. It connects VelaUX to GitHub,
GitLab, Google, LDAP, SAML or any OIDC or OAuth 2.0 provider through its
[connectors](https://dexidp.io/docs/connectors/), so VelaUX only ever talks OIDC to Dex.

This addon installs Dex on the hub beside VelaUX, and ships the **Dex Connector** Config template VelaUX reads each
connector from. It has no definitions.

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. On 1.11, enable the previous version:
`vela addon enable dex --version 0.7.0`.

## Enable

```shell
vela addon enable dex
```

This installs Dex chart `0.26.0` from `https://charts.dexidp.io` as the release `dex` in `vela-system`, running Dex
`v2.46.1`, and enables the velaux addon first if it isn't there. VelaUX proxies `/dex` to the Service
`dex.vela-system:5556`, so the release keeps that name and namespace.

Dex reads its config from the Secret `dex-config`, which VelaUX writes. Until VelaUX has, a Job writes VelaUX's own
starting config into it, only when the Secret doesn't exist, and never touches it after.

`installWith=flux` or `installWith=argo` hands the chart to Flux or Argo CD instead (fluxcd 4.0.0 or argocd 1.0.0 and
later). On those, Dex doesn't restart after a Platform Settings save: run
`kubectl -n vela-system rollout restart deploy/dex` after one.

## Use

Make a Config of the **Dex Connector** template for each identity provider, in VelaUX under **Configs** or with
`vela config create <name> --template dex-connector`, then save **Platform Settings** with Dex as the sign-in type.
Connectors reach Dex only on that save.

Keep client secrets out of the Configs: put each in a Secret in `vela-system`, name it in the addon's
`connectorSecrets`, and set the connector's secret field to `$` and the variable's name, such as
`$GITHUB_CLIENT_SECRET`. Dex reads it from its environment.

The full guide, with Keycloak and group examples, is at https://kubevela.io/addons/catalog/dex/guide.

## Upgrading from 0.7.0

```shell
vela addon upgrade dex --version 1.0.0 migration.enabled=true
```

1.0.0 takes over the release 0.7.0 installed through the fluxcd addon and upgrades it in place, keeping Dex's state,
so signed-in users stay signed in. See [docs/upgrading.md](docs/upgrading.md).

## Uninstall

```shell
vela addon disable dex
```

`dex-config`, the Dex Connector Configs and the twelve CRDs Dex keeps its state in stay behind; the guide has the lines
to clear them.
