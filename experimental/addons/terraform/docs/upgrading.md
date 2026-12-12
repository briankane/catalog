## Upgrading terraform-controller

Set `version` to a newer chart, from `0.9.0` on:

```shell
vela addon enable terraform version=0.9.2
```

`version` takes an exact version only: the CRDs Job applies one release's CRDs, ahead of the chart. A newer 0.x minor
is allowed, since terraform-controller ships its CRDs and its controller together. Going back to an older chart, a
patch included, is refused before anything changes.

## Upgrading from 1.1.3

terraform 1.1.3 installed terraform-controller 0.7.12 through the fluxcd addon: a Flux HelmRelease,
`vela-system/terraform-controller`, ran the chart as the Helm release `terraform-controller` in `vela-system`. 2.0.0
installs 0.9.1 as the same release, so the upgrade takes 1.1.3's release over in place. Turn on the migration that does
it:

```shell
vela addon upgrade terraform --version 2.0.0 migration.enabled=true
```

Without `migration.enabled` the upgrade is refused before anything changes:

```
upgrading from terraform-controller 1.1.3: its HelmRelease vela-system/terraform-controller still manages the release
terraform-controller, and the chart would clash with it. Set migration.enabled=true for the addon to take it over, or
suspend the HelmRelease yourself and set releaseName=terraform-controller
```

With it, the upgrade runs a short Job in `vela-system`, which suspends the HelmRelease, so Flux lets go of the release
without uninstalling it, and records the release's name. The CRDs Job then applies 0.9.1's CRDs, and the chart
upgrades the release from 0.7.12 to 0.9.1 in one go; the addon deletes the suspended HelmRelease. The migration Job
may read and patch that one HelmRelease, by name, and nothing else; that access goes once it has finished. `vela status
addon-terraform -n vela-system` shows its steps, `migrate-pre` and `migrate-post`, around the chart's. A refusal shows
there only as a step that isn't healthy; the reason is in the Job's log:

```shell
kubectl -n vela-system logs -l app.oam.dev/component --tail=20 --prefix | grep migrate-pre
```

What changes for what's running:

- **Configurations keep their state.** The state Secrets stay in `vela-system`, where 1.1.3 kept them, and the
  controller picks each Configuration up where it was: no new apply runs until its HCL or variables change.
- **The CRDs get 0.9's fields.** 1.1.3 installed the CRDs once and never upgraded them unless `upgradeCRD` was on, so
  on most clusters they predate `gitRef`, which the API server then drops. The CRDs Job brings them up to date.
  `upgradeCRD` is accepted and ignored.
- **The runner stays Terraform 1.1.** 1.1.3 ran `oamdev/docker-terraform:1.1.5`; 2.0.0's default, `terraform-1.1`, is
  the same Terraform 1.1.9 rebuilt as 1.1.6, by digest.
- **Stored `values` still win.** A `values.image.tag` or `values.terraformImage` from 1.1.3 overrides `version` and
  `runner` after the upgrade, as `values` always does, and `vela addon upgrade` can't remove a stored parameter. The
  parameters are in the `addon-secret-terraform` Secret in `vela-system`. Before the upgrade, remove those two from
  them, keeping the rest, with [jq](https://jqlang.org):

  ```shell
  if params=$(kubectl -n vela-system get secret addon-secret-terraform -o json | jq -ce '.data // {} |
    if has("addonParameterDataKey") then .addonParameterDataKey | @base64d | fromjson else map_values(@base64d) end |
    del(.values.image.tag, .values.terraformImage)') && [ -n "$params" ]; then
    kubectl -n vela-system patch secret addon-secret-terraform --type=json \
      -p "[{\"op\":\"replace\",\"path\":\"/data\",\"value\":{\"addonParameterDataKey\":\"$(printf %s "$params" | base64 | tr -d '\n')\"}}]"
  else
    echo "could not read the parameters in addon-secret-terraform: nothing changed" >&2
  fi
  ```

  It reads either form of the Secret, and patches it only once they are read and rewritten, so a failed read never
  empties them.
- **The terraform-aws, terraform-gcp and other provider addons keep working.** Their definitions, Configs and Providers
  are untouched, and they find the controller where they did. Move to the Config templates and `configuration` at
  your own pace; see the [guide](/addons/catalog/terraform/guide#credentials).

To take the release over yourself instead, suspend the HelmRelease, then upgrade naming the release:

```shell
kubectl -n vela-system patch helmreleases.helm.toolkit.fluxcd.io terraform-controller --type=merge -p '{"spec":{"suspend":true}}'
vela addon upgrade terraform --version 2.0.0 releaseName=terraform-controller
```
