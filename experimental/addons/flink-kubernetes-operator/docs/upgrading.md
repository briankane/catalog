## Upgrading from 1.4.0

1.4.0 installed the operator through the fluxcd addon, as a Flux `HelmRelease` named `flink-operator-helm` in the
addon's `namespace`, whose Helm release is called `<namespace>-flink-operator-helm`: `flink-operator-flink-operator-helm`,
unless you set `namespace`. 2.0.0 takes that release over and upgrades it in place to operator `1.16.1`, so the CRDs,
and every Flink resource in them, stay where they are, and running jobs keep running throughout.

The upgrade is also the fix for 1.4.0 as shipped. Its default chart, 1.9.0, is gone from `downloads.apache.org`, so a
fresh enable of 1.4.0 fails to fetch it, and its default image tag, `latest`, ran whichever operator Docker Hub had
then against the chart's 1.9.0 CRDs.

### cert-manager first

2.0.0 turns the admission webhook on, which needs the cert-manager addon 3.0.0 or later. 1.4.0 needed cert-manager
too, with no version, so most clusters run cert-manager 2.x, installed through the fluxcd addon as well. Upgrade it
first, by its own takeover, as its
[upgrading page](/addons/catalog/cert-manager/upgrading#upgrading-from-2x) says:

```shell
vela addon upgrade cert-manager migration.enabled=true
```

`createWebhook=false` keeps the webhook off, and cert-manager out of it; a stored `createWebhook=false`, which VelaUX
saved for every 1.4.0 enabled through it, keeps it off too.

### Taking the release over

```shell
vela addon upgrade flink-kubernetes-operator migration.enabled=true
```

In VelaUX, switch on **Run Migrations** under **Migrations** and choose **Upgrade**. Before the chart, on every cluster
1.4.0 deployed to, `takeover-1x` suspends the 1.4.0 `HelmRelease`, so Flux leaves the release alone when the upgrade
removes it, and records the release's name for the chart to upgrade. The CRDs Job applies 1.16.1's CRDs before the
chart, so the new operator never starts against 1.9's. `vela addon upgrade` keeps the 1.4.0 `namespace` and
`clusters` parameters, so it looks where 1.4.0 installed; changing `namespace` in the same upgrade is refused. With
`installWith=flux` or `argo`, which don't read the record, name the release too:
`releaseName=flink-operator-flink-operator-helm`.

1.4.0 also made the operator's namespace as a component of its own. The upgrade leaves it in place, released from the
addon, rather than deleting it, and the operator with it.

Without `migration.enabled=true`, or a `releaseName` of your own (below), the upgrade is refused before anything
changes, since the 1.4.0 `HelmRelease` still manages the release and the chart would clash with it. The refusal shows
in `vela status addon-flink-kubernetes-operator -n vela-system` as a `migrate-pre` step that doesn't finish; its Job's
log says why:

```shell
kubectl -n vela-system get jobs -o name | grep addon-flink-kubernetes-operator-migrate-pre | xargs -I{} kubectl -n vela-system logs {} --tail 20
```

### Taking it over yourself

Suspend the `HelmRelease` on every cluster 1.4.0 deployed to (run it with `--context` for each one), in the namespace
1.4.0 installed into, then upgrade naming the release:

```shell
NS=flink-operator   # the 1.4.0 namespace parameter, if you set one
kubectl --context <context> -n $NS patch helmrelease flink-operator-helm --type=merge -p '{"spec":{"suspend":true}}'
vela addon upgrade flink-kubernetes-operator releaseName=$NS-flink-operator-helm
```

:::warning
Do not skip the suspend. Without it, Flux uninstalls the release as soon as the upgrade removes its `HelmRelease`, and
the operator is down until KubeVela installs it again.
:::

### What changes

| 1.4.0 | 2.0.0 |
| --- | --- |
| Needs the fluxcd addon | Needs nothing else, unless `installWith=flux`. Disable fluxcd once nothing else uses it. |
| `flinkOperatorVersion`, default `1.9.0` | Accepted and ignored. `version` picks the operator, `1.16.1` by default, `1.13.0` or later. |
| `imageRepository`, `imageTag` (`latest`) | `imageTag` is accepted and ignored: the image runs at `version`'s tag. `imageRepository` is ignored at its default, and pulls from a mirror it names at `version`'s tag; `imageRegistry` is the new way. |
| `upgradeCRD` | Accepted and ignored. The CRDs Job applies each version's CRDs on every install and upgrade. |
| `createWebhook`, default `false` | Default `true`, needing cert-manager 3.0.0 or later. A stored `false` keeps it off. |
| `namespace`, `clusters`, `createJobServiceAccount` | Kept, with the same meaning. |
| The `flink-cluster` component | Kept for the Applications that use it, deprecated and hidden from VelaUX. Its job's account gets `edit` in its own namespace only, where 1.4.0 gave it `edit` in every namespace: the binding moves on the Application's next update. Write new ones with `flink/v1alpha1/deployment`. |

The operator itself jumps from 1.9 or whatever `latest` ran to 1.16.1 in one upgrade, which Apache supports:
resources survive any operator upgrade. Flink 1.13 and 1.14 jobs stop deploying, as they already did on any recent
`latest`: find them, and move them to Flink 1.19 or later, before you upgrade:

```shell
kubectl get flinkdeployments -A -o custom-columns=NAMESPACE:.metadata.namespace,NAME:.metadata.name,FLINK:.spec.flinkVersion
```
