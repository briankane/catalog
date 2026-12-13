## Upgrading from 0.7.0

Version 0.7.0 installed Dex `2.37.0` (chart `0.15.3`) through the fluxcd addon, as a Flux `HelmRelease` `dex` in
`vela-system` whose Helm release is plain `dex`, the same name 1.0.0 gives it. 1.0.0 takes that release over and
upgrades it in place to chart `0.26.0`, Dex `v2.46.1`:

```shell
vela addon upgrade dex --version 1.0.0 migration.enabled=true
```

In VelaUX, switch on **Run Migrations** under **Migrations** and choose **Upgrade**. Before the chart, `takeover-0x`
suspends the 0.7.0 `HelmRelease`, so Flux leaves the release alone when the upgrade removes it, and records the release
for the chart to upgrade.

What the upgrade keeps: the release itself (Helm upgrades it, so the Service VelaUX proxies to keeps its identity),
`dex-config`, your Dex Connector Configs, the KubeVela logo, and Dex's state, so signing keys, refresh tokens and
sessions carry over and signed-in users stay signed in. Dex restarts once, on the new version.

What goes: the `HelmRepository` `dex` the old version made, and its need for the fluxcd addon. Disable fluxcd
afterwards if nothing else uses it.

Without `migration.enabled=true`, or a `releaseName` of your own (below), the upgrade is refused before anything
changes, since the 0.7.0 `HelmRelease` still manages the release and the chart would clash with it:

```
upgrading from dex 0.x: its HelmRelease vela-system/dex still manages the release dex, and the chart would clash
with it. Set migration.enabled=true for the addon to take it over, or suspend the HelmRelease yourself and set
releaseName=dex
```

The `release-managed-by-0x` check runs as well, so an upgrade that names the release while its `HelmRelease` still
manages it waits at `migrate-pre` until you suspend it. The reason is in the Job's log:

```shell
kubectl -n vela-system logs "$(kubectl -n vela-system get jobs -o name | grep dex-migrate-pre)" --tail=20
```

### Installing with Flux

With `installWith=flux`, 1.0.0's `HelmRelease` is the same object as 0.7.0's, `vela-system/dex`: the takeover suspends
it, and 1.0.0 applies its new spec and resumes it, so Flux upgrades the release in place. Upgrade the fluxcd addon to
4.0.0 first: 1.0.0's `HelmRelease` is `v2`, which Flux 2.1 under fluxcd 3.x doesn't serve.

### Taking it over yourself

Suspend the `HelmRelease`, then upgrade naming the release:

```shell
kubectl -n vela-system patch helmrelease dex --type=merge -p '{"spec":{"suspend":true}}'
vela addon upgrade dex --version 1.0.0 releaseName=dex
```

:::warning
Do not skip the suspend. Without it, Flux uninstalls Dex as soon as the upgrade removes its `HelmRelease`, and nobody
can sign in to VelaUX through Dex until KubeVela installs it again.
:::

### Connector Configs

The Dex Connector template changes in two ways an existing Config feels only when it's next edited, since a Config
keeps what it was written with until then:

- An LDAP connector talks TLS unless `insecureNoSSL` is set. 0.7.0 defaulted to plain LDAP, so an LDAP Config that
  never set it switches to TLS when it's next saved. Set `insecureNoSSL: true` to keep plain LDAP.
- A SAML connector needs `ca` or `caData`; `ca` alone was required before.

Client secrets can now stay out of the Configs altogether, read from Secrets with `connectorSecrets`: see
[Keep the client secret out of the Config](/addons/catalog/dex/guide#keep-the-client-secret-out-of-the-config).
