## Upgrading from 3.1.2

The verified trivy-operator addon, 3.1.2, installed Trivy Operator 0.9.0 (chart 0.9.1, from 2022) through the fluxcd
addon, as a HelmRelease called `aqua-trivy-system-helm`. Flux named the release after its namespace,
`trivy-system-aqua-trivy-system-helm`, and the chart gave several of its cluster-wide objects, ClusterRoles,
ConfigMaps and Secrets, the plain names a new release wants too. So 4.0.0 can't install beside it, and Trivy Operator
doesn't support upgrading a release in place anyway: its own advice is to uninstall the old operator, then install the
new one. That's what the upgrade does, with `migration.enabled=true`:

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon upgrade trivy-operator migration.enabled=true
```

In VelaUX, switch on **Run Migrations** under **Upgrade** and choose **Upgrade**. On each cluster 3.1.2 ran on, the
upgrade checks Flux's helm-controller is running, deletes the old HelmRelease so that Flux uninstalls the release,
and waits until it has. Then the CRDs Job brings 3.1.2's eight CRDs up to the twelve 0.37.0 has, the chart installs
as the release `trivy-operator`, and KubeVela removes the old HelmRepository. [What an upgrade
runs](#what-an-upgrade-runs) lists each step, in order.

Nothing is scanned for the few minutes between the two. The reports stay throughout: the CRDs aren't touched by the
uninstall, and the new operator scans every workload again and rewrites them as it goes, so give it a while before
reading them. The 3.1.2 compliance report `nsa` goes with the old release; the new one is `k8s-nsa-1.0`.

### Before you start

- **Keep the namespace.** The upgrade finds 3.1.2's HelmRelease in the namespace the addon installs to, so an upgrade
  that changes `namespace` is refused. Upgrade with the namespace 3.1.2 had (`trivy-system`, unless you set it), and
  change it afterwards.
- **Keep the fluxcd addon enabled** until the upgrade has finished, as Flux does the uninstall. 4.0.0 itself needs no
  Flux, unless you choose `installWith=flux`.
- **The upgrade runs on every cluster 3.1.2 ran on.** If you narrow `clusters` in the same upgrade, a cluster left
  out keeps 3.1.2's HelmRelease until KubeVela deletes it, which also has Flux uninstall it there: the same end, with
  no new operator in its place.

### What changes

| 3.1.2 | In 4.0.0 |
| --- | --- |
| Trivy Operator 0.9.0, pinned | `version` picks the chart, 0.39.0 by default (Trivy Operator 0.37.0) |
| Installed through the fluxcd addon | Installed by KubeVela, or Flux or Argo CD with `installWith` |
| `upgradeCRD`, default false | Ignored: the CRDs are applied on every install and upgrade |
| `ignoreUnfixed` always on | Still on by default, and a parameter now |
| `trivy-check` | Kept as it was, deprecated: [`scan-check`](/addons/catalog/trivy-operator/definitions/trivy-operator-v1alpha1-scan-check) replaces it |

Applications using `trivy-check` keep working unchanged: the new operator runs its scans in the same namespace and
labels its reports the same way. KubeVela warns when one of them is updated, as the definition is deprecated. To move
one to `scan-check`, swap the step and read `message` where it read `result.message`:

```yaml
      - name: image-scan
        type: trivy-operator/v1alpha1/scan-check
        properties:
          component: frontend
          onFindings: warn
        outputs:
          - name: image-scan-result
            valueFrom: message
```

`onFindings: warn` keeps `trivy-check`'s behaviour, reporting without failing; leave it out to fail the workflow on
CRITICAL findings.

### Doing it by hand instead

Without `migration.enabled`, the upgrade from 3.1.2 is refused, naming it. The other way through is to disable 3.1.2
first, which has Flux uninstall the release, then enable 4.0.0 as a fresh install:

1. Disable 3.1.2, leaving the fluxcd addon enabled: `vela addon disable trivy-operator`.
2. Wait until the old release has gone, on each cluster: `kubectl -n trivy-system get helmrelease aqua-trivy-system-helm`
   answers NotFound.
3. Enable 4.0.0: `vela addon enable trivy-operator`.

Applications using `trivy-check` can't run while the addon is disabled, as the definition goes with it.

### When the upgrade is refused

A refusal shows only as the upgrade not becoming healthy; the reason is in the migration Job's log on the cluster
that refused:

```shell
kubectl -n vela-system logs -l app.oam.dev/name=addon-trivy-operator,batch.kubernetes.io/job-name --tail=3 --prefix
```

The Job keeps retrying, so fixing what it names (starting Flux's helm-controller, say) lets the upgrade carry on by
itself.

The steps run as Jobs of `ghcr.io/kubevela/addon-migrate`. Where clusters can't pull from ghcr.io, point
`migration.image` at a mirror's copy.
