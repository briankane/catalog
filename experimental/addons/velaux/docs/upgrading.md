## Upgrading from the 1.x addon

The velaux addon before 2.0.0 (1.9.5, or 1.12.0 from the released registry) made VelaUX's objects itself. The chart
makes the same objects under the same names (the `velaux-server` Deployment and Service, the `kubevela-ux`
ServiceAccount), and the Application stays `addon-velaux`, so the upgrade takes them over in place: a Job marks them,
and the `kubevela` namespace VelaUX made for its records, for the chart's Helm release first, as Helm adopts only an
object marked for it. The pod rolls once,
onto the new image, and VelaUX's records stay where they are: the `kubevela` namespace, or the database you named.

Two things change, and the upgrade names both until you acknowledge them:

- **`impersonation-default`**: `enableImpersonation` defaults to true. VelaUX acts as each signed-in user, so their own
  Kubernetes RBAC applies, and someone with no grants sees less than before. A `enableImpersonation=false` you set on
  1.x carries over; set it now to keep VelaUX acting as itself.
- **`legacy-rbac`**: the ClusterRoleBinding `clustergateway:kubevela:ux`, which bound the group `kubevela:ux` and
  VelaUX's ServiceAccount to cluster-admin, and the long-lived token Secret `kubevela-ux-token` are removed. VelaUX 1.12
  uses neither. Anything else that borrowed that token, or acts in that group, loses its access.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon upgrade velaux --acknowledge impersonation-default --acknowledge legacy-rbac
```

Upgrade with the vela installer, the 1.x addon's only one, and switch `installWith` afterwards if you want Flux or Argo
CD: the move to 2.0.0 refuses another installer in the same step. A `dbURL` from 1.x carries over and still works, but
it keeps the password in the Application; move it into a Secret and set `dbURLSecret` in its place.

The upgrade can't remove a stored parameter, so clear `dbURL` from the stored ones by hand once you've moved it:

```shell
kubectl get secret addon-secret-velaux -n vela-system -o jsonpath='{.data.addonParameterDataKey}' | base64 -d |
  jq -c 'del(.dbURL)' | base64 | tr -d '\n' |
  xargs -I{} kubectl patch secret addon-secret-velaux -n vela-system -p '{"data":{"addonParameterDataKey":"{}"}}'
```

## Moving from velaux-prerelease

velaux-prerelease installs the same objects under another Application, so this addon refuses to install beside it.
Disable it first: VelaUX's records stay in its datastore and this addon picks them up. A prerelease of VelaUX is a
`version` here, such as `version=1.13.0-alpha.1`.

```shell
vela addon disable velaux-prerelease
vela addon enable velaux
```

## Moving back

VelaUX migrates its records forward only, so the addon refuses any move to an earlier version.
