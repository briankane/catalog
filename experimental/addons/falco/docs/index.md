---
title: Falco
---

The falco addon runs [Falco](https://falco.org), which watches what every container on a node does (the processes it
starts, the files it opens, the connections it makes) and raises an alert when that matches a rule, such as a shell
in a container or a read of `/etc/shadow`. It installs Falco through the
[Falco Operator](https://github.com/falcosecurity/falco-operator), with
[Falcosidekick](https://github.com/falcosecurity/falcosidekick) to count the alerts and send them on, and tags every
alert with the Application and component whose pod raised it.

Apps then add their own rules, switch off a rule for a component that trips it by design, and hold a rollout until
its pods have run a while with no alerts, right beside themselves in their Application.

The addon's definitions are the `v1alpha1` API line of the `falco` crate, so an Application names each one in full,
as `falco/v1alpha1/rules`; the installed definition is `falco-v1alpha1-rules`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each
has its own reference page, linked from the [addon's overview](/addons/catalog/falco/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable falco
```

This installs, into `falco`, on every cluster or the ones `clusters` names:

1. the `falco-operator` chart `0.4.0` from `https://falcosecurity.github.io/charts`, after a Job applies its CRDs;
2. the `falcosidekick` chart `0.14.3`, which receives every alert;
3. a Falco, as the operator runs it: a DaemonSet on every node, control-plane nodes included, using the
   `modern_ebpf` driver, with the container plugin and Falco's stable rules.

Check it's running:

```shell
vela status addon-falco -n vela-system
kubectl get falco,rulesfiles,plugins,configs -n falco
```

The addon reports healthy once Falco is available on each cluster. The `modern_ebpf` driver needs a kernel of 5.8 or
later with BTF, which every current distribution and Docker Desktop have; for an older kernel, `falcoConfig` can
switch `engine.kind` to `kmod` or `ebpf`.

### Versions and upgrades

`version` is the Falco Operator chart's version, exact. The operator is young (its API is `v1alpha1`), so the addon
knows the CRDs of each minor it was built for, `0.4` today, and refuses a newer minor, naming the addon upgrade it
needs. Within a minor any patch is fine. Upgrades move one minor at a time, and the addon refuses a downgrade:

```shell
vela addon upgrade falco version=0.4.1
```

`falcoVersion` runs a different Falco than the one the operator pins (0.45.2 on chart 0.4.0).

### CRDs

A Job applies the operator's six CRDs from the `falcosecurity/charts` repository at the chart's tag, before the
chart, on every installer, as the chart's `crds/` folder never upgrades. `crdsURL` points the Job at a mirror holding
the same layout, for clusters that can't reach GitHub.

### Installing with Flux or Argo CD

`installWith=flux` installs each chart as a Flux HelmRelease and needs the fluxcd addon 4.0.0 or later;
`installWith=argo` writes an Argo CD Application per chart, and needs the argocd addon 1.0.0 or later. Both are in
the experimental registry, and the addon enables either dependency when it is missing; an older one already enabled is
refused. The addon writes the Falco itself once Flux or Argo CD has the operator running, and waits for it as on a
plain install.

```shell
vela addon enable falco installWith=flux
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/falco/parameters) page. For a chart
setting with no parameter, the hidden `values` parameter passes chart values as they are, keyed by chart,
`falco-operator` or `falcosidekick`. They override what the parameters set. The charts' values are in
[falco-operator's values.yaml](https://github.com/falcosecurity/charts/blob/falco-operator-0.4.0/charts/falco-operator/values.yaml)
and [falcosidekick's](https://github.com/falcosecurity/charts/blob/falcosidekick-0.14.3/charts/falcosidekick/values.yaml).
Nothing checks them, so use it at your own risk.

- `defaultRules` picks Falco's own rule sets: `stable` is on, `incubating` and `sandbox` are off. The newer sets fire
  far more often: on a quiet test cluster the incubating set raised hundreds of `Unexpected UDP Traffic` alerts in a
  few minutes. Turn them on to try them, not by default. `rulesVersions` sets each set's tag on `ghcr.io`, a major such
  as `5` to follow that line's fixes, or a full version to hold it still; the stable set is on 5, the other two on 6.
- `minPriority` is the least priority Falco raises an alert at, `debug` by default, so every rule that matches is
  counted.
- `falcoConfig` sets more of `falco.yaml`, over the addon's own settings, such as buffer sizes or the driver:

  ```shell
  vela addon upgrade falco falcoConfig.outputs_queue.capacity=100000
  ```

- `resources`, `nodeSelector`, `tolerations`, `affinity` and `priorityClassName` place and size the Falco pods. They
  tolerate the control-plane taint by default, so control-plane nodes are watched too; setting `tolerations` replaces
  that.
- `imageRegistry` and `imagePullSecrets` pull every image from a mirror.

Already running Falco from Falco's own `falco` chart? See [Falco from its classic chart](#falco-from-its-classic-chart)
below. For the operator or Falcosidekick installed by hand, or by your own Argo CD or Flux,
[Already running falco?](/addons/catalog/falco/already-running) has what the addon does with them, what it refuses,
and how to hand them over.

## Alerts

Falco writes each alert to its log and sends it to Falcosidekick, which counts it for Prometheus and passes it on.
Every alert carries `vela_app` and `vela_component`, from the labels KubeVela puts on the pods it makes, beside
Falco's own `k8s.ns.name` and `k8s.pod.name`. A pod no Application made has `<NA>` in both.

```shell
kubectl logs -n falco -l app.kubernetes.io/name=falco -c falco --tail=20
```

`alerts` sets where Falcosidekick sends them:

| Parameter | Sends to |
| --- | --- |
| `alerts.alertmanagerURL` | Alertmanager, such as the prometheus addon's at `http://prometheus-alertmanager.monitoring:9093`. Each alert's fields are its labels, `vela_app` and `vela_component` among them. |
| `alerts.lokiURL` | Loki, such as the loki addon's at `http://loki.o11y-system:3100`, with `vela_app`, `vela_component`, the rule and the priority as stream labels. |
| `alerts.secret` | Any other Falcosidekick output (Slack, Teams, webhooks, cloud queues), from the keys of a Secret in the addon's namespace, named as Falcosidekick's environment variables, such as `SLACK_WEBHOOKURL`. |

`alerts.minPriority` sends only alerts at or above a priority to those outputs; the counts still include every alert.
`alerts.enabled=false` runs Falco alone, with alerts in its log only, and refuses any of the outputs above.

```shell
vela addon upgrade falco alerts.alertmanagerURL=http://prometheus-alertmanager.monitoring:9093 alerts.lokiURL=http://loki.o11y-system:3100
```

### Monitoring

`monitoring=true` has the prometheus addon scrape Falco's own metrics and Falcosidekick's alert counts,
`falcosecurity_falcosidekick_falco_events_total`, labelled by rule, priority, namespace, pod, `vela_app` and
`vela_component`. The `runtime-check` step reads them. `dashboards=true` adds Falcosidekick's Grafana dashboards for
the grafana addon to load.

```promql
sum by (vela_app, rule) (increase(falcosecurity_falcosidekick_falco_events_total{priority_raw=~"warning|error|critical"}[1h]))
```

### The UI

`ui.enabled=true` runs the Falcosidekick UI, a page listing recent alerts, with a Redis to keep them (for `ui.ttl`).
It sits behind a login, which the addon generates on first enable, as `admin` with a random password, into the
Secret `falcosidekick-ui-login` in `vela-system` (`ui.loginSecret`), key `FALCOSIDEKICK_UI_USER`, as
`user:password`, and copies into the addon's namespace. Set your own by writing that Secret before enabling, or with
`secretSource=external-secrets` and `uiLogin`, from a secret store. The password never appears in the Application or
its ResourceTracker.

```shell
kubectl get secret falcosidekick-ui-login -n vela-system -o jsonpath='{.data.FALCOSIDEKICK_UI_USER}' | base64 -d
kubectl port-forward -n falco svc/falcosidekick-ui 2802
```

## Rules for an app

The `rules` component puts rules of your own on every node Falco runs on, and turns off upstream rules that don't
suit you. The `exception` trait stops named rules alerting on one component's pods. Both write a Rulesfile into the
addon's namespace, as Falco reads rules only from its own; `falcoNamespace` names it where the addon runs elsewhere.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: falco-rules
  namespace: platform
spec:
  components:
    - name: packages
      type: falco/v1alpha1/rules
      properties:
        rules:
          - name: Package manager in container
            description: Someone installed a package in a running container, rather than in its image
            condition: spawned_process and container and proc.name in (apt, apt-get, apk, yum, dnf)
            output: Package manager run in a container (command=%proc.cmdline container=%container.name)
            priority: WARNING
```

```yaml
      traits:
        - type: falco/v1alpha1/exception
          properties:
            rules: [Read sensitive file untrusted]
```

The operator installs a Rulesfile on every node and Falco reloads it within seconds, so a rule's health says the file
is on every node. It can't say Falco took it: the operator doesn't report that. A rule Falco can't load, a `disable`
or an exception naming a rule that isn't loaded, makes Falco refuse the whole set it's reloading. It keeps running on
the rules it had, so nothing stops watching, but the change waits until you fix the file, and so does every change
after it. After changing rules, check Falco's log:

```shell
kubectl logs -n falco -l app.kubernetes.io/name=falco -c falco --since=5m | grep 'hot restart failure'
```

A rule that needs a newer Falco is caught before that: the operator holds the file back and the component shows why,
such as `requires engine_version_semver >= 99.0.0 but Falco reports 0.65.0`.

## Holding a rollout on alerts

The `runtime-check` workflow step watches an Application's pods for Falco alerts for a while after its deploy, and
fails the workflow as soon as one at `failOn` or above shows: a soak before promoting. It needs `alerts.enabled` and
`monitoring` on, and the prometheus addon.

```yaml
  workflow:
    steps:
      - name: deploy
        type: deploy
        properties:
          policies: []
      - name: soak
        type: falco/v1alpha1/runtime-check
        properties:
          window: 10m
```

The step runs on the hub and asks one Prometheus, so where an Application runs on other clusters, that Prometheus must
scrape Falcosidekick on each of them.

## AppArmor

The operator installs rules and plugins through a sidecar in each Falco pod that tells Falco to reload with a
`SIGHUP`. On nodes running AppArmor (Ubuntu's, for one) the container runtime's default profile blocks that signal, so
reloads fail quietly while every object reports healthy. `appArmorUnconfined`, on by default, runs the sidecar
unconfined so reloads work. Set it `false` where policy forbids unconfined containers, and restart the Falco pods
after a rules change instead (`kubectl rollout restart daemonset/falco -n falco`).

## Falco from its classic chart

Falco's own `falco` chart, `helm install falco falcosecurity/falco`, runs Falco as a DaemonSet without the operator.
The addon doesn't detect it: its releases are `falco-operator` and `falcosidekick`, so it installs beside the classic
chart, and every node then runs two Falcos, each raising every alert. Move over by uninstalling the classic chart
first:

```shell
helm uninstall falco -n falco
vela addon enable falco
```

What the classic chart set moves as follows:

| Classic chart value | In the addon |
| --- | --- |
| `customRules` | A `rules` component, one per file |
| `falco.rules_files`, `falcoctl.config.artifact` | `defaultRules`, `rulesVersions`, or a `rules` component with `oci` |
| `driver.kind` | `falcoConfig.engine.kind` |
| `falco.*` settings | `falcoConfig` |
| `falcosidekick.enabled` and `falcosidekick.config.*` | `alerts`, or `values.falcosidekick.config` |
| `tolerations`, `nodeSelector`, `resources` | The same parameters |

Between the uninstall and the addon's Falco coming up, the nodes go unwatched for a minute or two.

## Falco, Trivy or Tetragon

| | Falco (this addon) | [trivy-operator](/addons/catalog/trivy-operator/) | [Tetragon](https://tetragon.io) |
| --- | --- | --- | --- |
| Looks at | What runs: syscalls, as they happen | What's deployed: images, configuration, RBAC, before and while it runs | What runs: syscalls and kernel functions, as they happen |
| Tells you | An alert per matching event | Reports per workload: vulnerabilities, misconfigurations, exposed secrets | Events, and can stop a process or a call in the kernel |
| Acts | Alerts only | Reports only | Can enforce: kill a process, block a call |
| Rules | A large maintained rule set, ready to use | Its scanners' databases | Policies you write (TracingPolicy) |

Trivy and Falco complement each other: Trivy finds what's wrong in what you ship, Falco notices when something
behaves wrongly at run time. Falco and Tetragon overlap; pick Falco for alerting on a maintained rule set with little
to write, Tetragon where you need to enforce, or already run Cilium, which it comes from.

## Multiple clusters

`clusters` names the clusters to install on; without it the addon installs on every cluster, each watched by a Falco
of its own. Rules and exceptions go wherever their Application deploys, so deploy a `rules` Application to every
cluster whose Falco should load it.

## Disabling

```shell
vela addon disable falco
```

It's refused while Applications use the addon's definitions; `--force` disables it anyway. Delete those Applications
first, so their Rulesfiles go while the operator can still remove them from the nodes. Disabling deletes the Falco,
its rules, plugin and settings first, then uninstalls Falcosidekick and the operator. It leaves, on every installer:

- The operator's six CRDs, empty. Delete them once nothing else uses them:

  ```shell
  kubectl get crd -o name | grep falcosecurity.dev | xargs kubectl delete
  ```

- The UI's login Secret `falcosidekick-ui-login` in `vela-system`, so enabling again keeps the same login:

  ```shell
  kubectl delete secret falcosidekick-ui-login -n vela-system
  ```

- The namespace. Once nothing else of yours is in it, on each cluster the addon ran on:

  ```shell
  kubectl delete namespace falco
  ```
