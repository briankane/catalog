---
title: Dex
---

The dex addon installs [Dex](https://dexidp.io/), the OpenID Connect provider VelaUX signs in through. Dex sits between
VelaUX and the identity provider your people already use (GitHub, GitLab, Google, LDAP, SAML, or any OIDC or OAuth 2.0
provider), so VelaUX only ever talks OIDC to Dex, and Dex talks to the rest through its
[connectors](https://dexidp.io/docs/connectors/).

The addon has no definitions. What it gives you is Dex itself, on the hub beside VelaUX, and the **Dex Connector**
Config template, which is how you tell VelaUX about each connector.

:::info
Version 1.0.0 of the addon needs KubeVela 1.12 or later. It installs Dex with the built-in
[`helmchart`](/docs/next/end-user/components/references#helmchart) component and no longer needs the fluxcd addon.
Coming from 0.7.0? See [Upgrading from 0.7.0](/addons/catalog/dex/upgrading#upgrading-from-070).
:::

## Install

```shell
vela addon enable dex
```

This installs Dex chart `0.26.0` from `https://charts.dexidp.io` as the Helm release `dex` in `vela-system`, on the hub
only. On `0.26.0` the addon runs Dex `v2.46.1` rather than the chart's `v2.46.0`: the one change between them is that
`v2.46.1` no longer trusts the compromised eMudhra intermediate certificates, which matters to a connector talking TLS
to your identity provider. The addon needs the velaux addon, and enables it first if it isn't there.

Check it's running:

```shell
vela addon status dex
kubectl -n vela-system get deploy dex
```

Dex runs on the hub alone, because VelaUX does: the browser never talks to Dex directly. VelaUX proxies `/dex` to the
Service `dex.vela-system:5556`, so keep the release named `dex` and in `vela-system`. If you do set `releaseName`, the
Service is renamed with it, and the velaux addon's `dexServer` must follow.

The parameters are on the [parameters page](/addons/catalog/dex/parameters).

### Dex's config

Dex reads its whole config from the Secret `dex-config` in `vela-system`, key `config.yaml`. VelaUX owns that Secret: it
writes it when you save **Platform Settings**, with the address VelaUX is served at, the connectors you have
configured, and the client VelaUX signs in with.

VelaUX only writes it the first time someone opens its settings or sign-in page, though, and Dex can't start without
it. So when you enable the addon, a short Job, `dex-config-init`, writes the same starting config VelaUX would, with a
random client secret made in the Job's pod, **only if the Secret isn't there yet**. It never updates or replaces it,
and it doesn't own it. Whatever VelaUX writes later stays as VelaUX wrote it.

The Job's account can read that one Secret, and create Secrets in `vela-system`: Kubernetes RBAC can't limit `create`
to a name, so it could create any Secret there. It runs once and then stops; its pod and account go with the addon.

If your VelaUX reads its Dex config from another Secret (the velaux addon's `dexConfigSecret`), set the addon's
`configSecret` to the same name.

Dex restarts once on its very first start, while it creates the twelve CRDs it keeps its state in. That's expected.

### Installing with Flux or Argo CD

The chart installs with KubeVela's built-in `helmchart` component by default. If your platform runs its charts through
Flux or Argo CD, have the addon hand Dex to them instead:

| `installWith` | The addon creates | Needs |
| --- | --- | --- |
| `vela` (default) | the Helm release, through `helmchart` | nothing else |
| `flux` | a HelmRepository and HelmRelease `dex` in `vela-system` | the fluxcd addon 4.0.0 or later (Flux 2.3 or later) |
| `argo` | an Argo CD Application `dex` in `argocd` | the argocd addon 1.0.0 or later (Argo CD 3.1 or later) |

Both are in the experimental registry for now.

:::caution
VelaUX restarts Dex after each change to its config by editing the addon's `dex` component, which only the `vela`
installer has. **On `flux` and `argo`, saving Platform Settings changes `dex-config` but Dex keeps running on the old
one** until you restart it:

```shell
kubectl -n vela-system rollout restart deploy/dex
```
:::

### Chart version

`version` takes an exact chart version, or a range within one 0.x minor such as `~0.26.0`, at `0.15.3` or later. A range
upgrades Dex whenever a newer chart in it is published, which is why the default is exact. Only `0.26.0` exactly gets
Dex `v2.46.1`; a range runs whatever Dex its chart ships.

### Values

Anything the parameters don't cover goes in `values`, applied over what the parameters set. The chart's values for the
pinned version are in its
[values.yaml](https://github.com/dexidp/helm-charts/blob/dex-0.26.0/charts/dex/values.yaml).

A list in `values` replaces the addon's whole list. So `values.envVars` drops the variables `connectorSecrets` sets,
and the KubeVela look, and `values.volumes` or `values.volumeMounts` drop the KubeVela logo: repeat what you want to
keep.

## Already running Dex

See [Already running Dex?](/addons/catalog/dex/already-running) for how the addon takes on a Dex that's already
installed.

## Connect an identity provider

Each connector is a Config of the **Dex Connector** template, in `vela-system`. Make one in VelaUX under **Configs**,
**Dex Connector**, or with the CLI:

```shell
vela config create github --template dex-connector \
  type=github \
  github.clientID=Iv1.0123456789abcdef \
  'github.clientSecret=$GITHUB_CLIENT_SECRET' \
  github.redirectURI=https://vela.example.com/dex/callback
```

The redirect URI is always VelaUX's address followed by `/dex/callback`, and it's what you register with the provider.
The Config's name is the connector's ID and the name Dex shows on its sign-in page.

Then, in VelaUX, open **Platform Settings**, choose Dex as the sign-in type and save. **Connectors reach Dex only when
Platform Settings are saved**: creating or editing a Config alone changes nothing until the next save.

### Keep the client secret out of the Config

The Dex Connector template isn't sensitive, so anyone who can read Configs can read what's typed into one. Rather
than typing a client secret in, put it in a Secret in `vela-system` and have Dex read it as an environment variable:

```shell
kubectl -n vela-system create secret generic github-oauth --from-literal=clientSecret=<the secret>
vela addon enable dex \
  'connectorSecrets[0].env=GITHUB_CLIENT_SECRET' \
  'connectorSecrets[0].secret=github-oauth' \
  'connectorSecrets[0].key=clientSecret'
```

Then set the connector's secret field to `$GITHUB_CLIENT_SECRET`, as above. Dex expands `$` and a variable's name in
its connectors' settings, so the secret never passes through the Config, VelaUX or KubeVela. Changing
`connectorSecrets` restarts Dex. Every secret field takes this, LDAP's `bindPW` too.

Dex expands variables from `v2.38.0` (chart `0.16.0`). A literal secret that has a `$` in it is expanded too, so give
that one through a Secret as well.

The Secret can come from anywhere, as long as it's in `vela-system` before Dex restarts: by hand, from your GitOps
repository, or from the external-secrets addon with an `external-secrets/v1alpha1/external-secret` component in an
Application in `vela-system`.

### Sign in through Keycloak

Register Dex with Keycloak as a `keycloak/v1alpha1/oidc-client` component (the keycloak addon's) in an Application in
`vela-system`, redirect URI VelaUX's address followed by `/dex/callback`. That component reads the client secret from a
Secret you make, `dex-oidc-client` here, key `client-secret`; Dex reads the same Secret:

```shell
vela addon enable dex \
  'connectorSecrets[0].env=KEYCLOAK_CLIENT_SECRET' \
  'connectorSecrets[0].secret=dex-oidc-client' \
  'connectorSecrets[0].key=client-secret'
vela config create keycloak --template dex-connector \
  type=oidc \
  oidc.issuer=https://keycloak.example.com/realms/platform \
  oidc.clientID=dex \
  'oidc.clientSecret=$KEYCLOAK_CLIENT_SECRET' \
  oidc.redirectURI=https://vela.example.com/dex/callback
```

Save Platform Settings, and **Log in with keycloak** shows on Dex's sign-in page.

### Groups

VelaUX's group mappings read a `groups` claim. Each connector has the fields to fill it:

| Connector | Set |
| --- | --- |
| `github` | `orgs`, with the `teams` that count; a user's teams become `org:team` groups. `loadAllGroups` reads every org and team, `teamNameField` picks name or slug |
| `gitlab` | `groups` |
| `oidc` | `scopes` with `groups` where the provider wants it asked for, `insecureEnableGroups: true`, and `claimMapping.groups` where the provider names the claim differently. `getUserInfo` reads claims the ID token leaves out |
| `ldap` | `groupSearch`: `baseDN`, `filter`, and `userMatchers` saying how a group names its members |
| `saml` | `groupsAttr` |

### TLS to the provider

LDAP talks TLS unless you set `insecureNoSSL: true`. Give its root CA as `rootCAData`, base64-encoded PEM, rather than
`rootCA`, a path in Dex's pod that nothing mounts. SAML's signing CA is the same: `caData`, or `ca` for a path you
mount with `values`; one of the two is needed. The OAuth connector's `rootCAs` takes one path or a list.

## Known limitations

- On `flux` and `argo`, Dex doesn't restart after a Platform Settings save: [restart it yourself](#installing-with-flux-or-argo-cd).
- Connectors reach Dex only when Platform Settings are saved, not when a Config changes.
- VelaUX rewrites `dex-config` on every save from what it models, so a hand edit to it (another static client, say) is
  lost at the next save.
- The Dex Connector template isn't sensitive: keep secrets in Secrets, [as above](#keep-the-client-secret-out-of-the-config).

## Uninstall

```shell
vela addon disable dex
```

This removes Dex and the KubeVela logo Secret. It leaves, in `vela-system`:

- `dex-config`, VelaUX's;
- the Dex Connector Configs;
- the Secrets you made for `connectorSecrets`;
- the twelve CRDs Dex made at start, and everything in them: signing keys, refresh tokens, offline sessions, the
  password database, device codes. Neither Helm nor KubeVela tracks them, since Dex made them.

Enabling the addon again picks all of it up, so signed-in users and their refresh tokens survive a disable and enable.
To clear Dex's state for good:

```shell
kubectl delete crd \
  authcodes.dex.coreos.com authrequests.dex.coreos.com authsessions.dex.coreos.com \
  connectors.dex.coreos.com devicerequests.dex.coreos.com devicetokens.dex.coreos.com \
  oauth2clients.dex.coreos.com offlinesessionses.dex.coreos.com passwords.dex.coreos.com \
  refreshtokens.dex.coreos.com signingkeies.dex.coreos.com useridentities.dex.coreos.com
kubectl -n vela-system delete secret dex-config
```

Deleting `dex-config` signs everyone out of VelaUX through Dex until Platform Settings are saved again.
