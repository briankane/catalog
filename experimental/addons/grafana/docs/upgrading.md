## Upgrading from 0.4.4

The verified grafana addon, 0.4.4, ran Grafana 8.5.3 itself, with no chart, and pushed its dashboards and data
sources through the vela-prism addon. 1.0.0 takes its Service over in place and starts Grafana again from the chart, so
Grafana keeps its address, `grafana.o11y-system:3000`, and the admin Secret the vela-prism addon reads stays where it
is:

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable grafana migration.enabled=true
```

In VelaUX, switch on **Run Migrations** under **Upgrade** and choose **Upgrade**. The upgrade checks Grafana is as 0.4.4
made it, hands its Service and ServiceAccount to the chart, replaces the admin password if it's still 0.4.4's default,
`kubevela`, and recreates the Grafana Deployment, whose selector the chart changes and Kubernetes can't. After the
chart it deletes the copy of the password 0.4.4's VelaUX Config left beside Grafana. [What an upgrade
runs](#what-an-upgrade-runs) lists each step, in order.

Nothing is lost by the restart: 0.4.4 kept Grafana's database on an `emptyDir`, even with `storage` set, so every
restart started Grafana empty and 0.4.4's workflow filled it again.

### What changes

| 0.4.4 | In 1.0.0 |
| --- | --- |
| The admin from `adminUser` and `adminPassword`, default `admin` and `kubevela` | The Secret `grafana.default`, as before. A password still `kubevela` is replaced with a random one; any other carries over. Both parameters are ignored from now on, and VelaUX's Config no longer holds them |
| Eight dashboards, pushed through vela-prism | KubeVela System, from a ConfigMap. The prometheus addon's dashboards cover workloads, nodes and the API server |
| Prometheus, Loki and Kubernetes API data sources, from the `prometheus-server` and `loki` Configs | None by default. The prometheus addon brings its own; for the others, a [`datasource`](/addons/catalog/grafana-operator/definitions/grafana-operator-v1alpha1-datasource) component. The Kubernetes API data source, and its read access to every object in the cluster, Secrets included, are gone |
| `kubeEndpoint`, `image` | Ignored. `version` picks Grafana, `imageRegistry` a mirror |
| `cpu`, `memory` | Still read, as both requests and limits, until `resources` is set |
| `install=false` | Read as `chartInstall=false` |
| `clusters` | Now honoured: it used to be ignored, Grafana always on the hub. The default is still the hub |
| `storage`, `storageClassName` | Now give Grafana a volume. 0.4.4's claim `grafana-storage` was never mounted; it stays, unused, for you to delete |

KubeVela's GC deletes 0.4.4's dashboards and data sources through the vela-prism addon after the upgrade, so keep
vela-prism and o11y-definitions enabled until it has finished. The vela-prism `Grafana` called `default`, which is the
admin Secret, is released rather than deleted, as is the `o11y-system` namespace.
Applications of your own on o11y-definitions keep working beside 1.0.0; [Moving from
o11y-definitions](/addons/catalog/grafana/moving-from-o11y-definitions) moves them onto grafana-operator.

`vela addon upgrade` can't remove a stored parameter, so a password set in `adminPassword` stays in the
`addon-secret-grafana` Secret in `vela-system`. 1.0.0 never reads it; remove it, keeping the other parameters, with
[jq](https://jqlang.org):

```shell
if params=$(kubectl -n vela-system get secret addon-secret-grafana -o json | jq -ce '.data // {} |
  if has("addonParameterDataKey") then .addonParameterDataKey | @base64d | fromjson else map_values(@base64d) end |
  del(.adminUser, .adminPassword)') && [ -n "$params" ]; then
  kubectl -n vela-system patch secret addon-secret-grafana --type=json \
    -p "[{\"op\":\"replace\",\"path\":\"/data\",\"value\":{\"addonParameterDataKey\":\"$(printf %s "$params" | base64 | tr -d '\n')\"}}]"
else
  echo "could not read the parameters in addon-secret-grafana: nothing changed" >&2
fi
```

The steps run as Jobs of `ghcr.io/kubevela/addon-migrate`. Where clusters can't pull from ghcr.io, point
`migration.image` at a mirror's copy.

### When the upgrade is refused

Without `migration.enabled=true` the upgrade is refused before anything changes:

```
upgrading from grafana 0.4.4, which ran Grafana itself: the chart can't install over it. Set migration.enabled=true
for the addon to take its Service over in place and start Grafana again from the chart, or disable 0.4.4 first and
enable this version fresh
```

When Grafana doesn't look as 0.4.4 made it, `installed-by-0x` stops the upgrade at `migrate-pre`, changing nothing,
and names what it found. The reason is in the Job's log:

```shell
kubectl -n vela-system logs -l app.oam.dev/name=addon-grafana,batch.kubernetes.io/job-name --tail=3 --prefix
```

### What an upgrade runs

| Step | Phase | Does |
| --- | --- | --- |
| `detect-0x` | | Reports 0.4.4 while Grafana's Deployment is still the 0.4.4 addon's |
| `installed-by-0x` | pre | Refuses a takeover of a Grafana that isn't as 0.4.4 made it |
| `takeover-0x` | pre | Stamps Helm's ownership on the Service and ServiceAccount `grafana` |
| `rotate-default-password-0x` | pre | Deletes the admin Secret while its password is `kubevela`, so the addon generates one, or copies yours from `vela-system` |
| `recreate-0x` | pre | Deletes 0.4.4's Grafana Deployment, for the chart to make again |
| `clean-up-0x` | post | Deletes `grafana.grafana-vela`, the password's copy beside Grafana |

Each migration can be switched off under `migration`, such as `migration.rotate-default-password-0x=false`.
