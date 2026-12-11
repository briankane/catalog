## Upgrading from 0.3.2

The verified loki addon, 0.3.2, ran Loki 2.6.1 itself, with no chart, and its own log agents (Vector or Promtail) and
an event logger on every cluster. 1.0.0 installs Loki from the chart instead, so the upgrade deletes 0.3.2's Loki and
starts the chart's in its place, at the same address, `loki.o11y-system:3100`:

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable loki migration.enabled=true
```

In VelaUX, switch on **Run Migrations** under **Upgrade** and choose **Upgrade**.

**The logs 0.3.2 kept aren't carried over.** 0.3.2 kept them on an `emptyDir` unless `storage` was set, and in a
schema Loki 3.7 doesn't read. Nothing is collected for the minute or so the chart's Loki takes to start.

The upgrade checks the Deployment, Service and ConfigMap `loki` are 0.3.2's, and that nothing still uses 0.3.2's
vector-controller (below), then deletes 0.3.2's Loki for the chart. [What an upgrade runs](#what-an-upgrade-runs)
lists each step.

### What changes

| 0.3.2 | In 1.0.0 |
| --- | --- |
| Vector or Promtail agents on every cluster (`agent`, `stdout`, `promtailImage`, `vectorImage`, `lokiURL`) | Gone, with no dependency on an agent: the [vector addon](/addons/catalog/vector/) collects logs, with a `loki` sink (see [Send logs to it](/addons/catalog/loki/#send-logs-to-it)). The parameters are accepted and ignored |
| The `stdout-logs` trait, through vector-controller (`vectorControllerImage`) | Gone, with vector-controller and its `configs.vector.oam.dev` CRD. Use the vector addon's `vector/v1alpha1/logs` trait. The upgrade is refused while any vector `Config` remains |
| The event logger, on every cluster, read by the agents | Kubernetes events still reach Loki, pushed by Grafana Alloy beside Loki with no agent needed, from the clusters Loki runs on. See [Kubernetes events](/addons/catalog/loki/#kubernetes-events) |
| `clusters`: where the agents ran; Loki was always on the hub | Where Loki runs, default the hub. An upgrade with `clusters` leaving out `local` is refused rather than moving Loki |
| `storage` unset: an `emptyDir` | A 10Gi volume. With `storage` set, 0.3.2's claim `loki-storage` stays, unused, for you to delete |
| Everything kept for ever | 31 days, `retention.period` |
| `image` | Ignored. `version` picks Loki, `imageRegistry` a mirror |
| `agentOnly=true` | Read as `chartInstall=false`: no Loki, and nothing to clear |
| `file-logs` | Kept, with a pinned Vector and an `endpoint` |

0.3.2's agents, its event logger and vector-controller go when the upgrade finishes. The `o11y-system` namespace and
the `loki-storage` claim are released rather than deleted. The VelaUX Config `loki-vela` 0.3.2 wrote stays as it is,
and still names Loki's address.

The steps run as Jobs of `ghcr.io/kubevela/addon-migrate`. Where clusters can't pull from ghcr.io, point
`migration.image` at a mirror's copy.

### When the upgrade is refused

Without `migration.enabled=true` the upgrade is refused before anything changes:

```
upgrading from loki 0.3.2, which ran Loki itself: the chart can't install over it. The logs 0.3.2 kept aren't carried
over, and none are collected for the minute the chart's Loki takes to start. Set migration.enabled=true for the addon to
delete 0.3.2's Loki and install the chart's, or disable 0.3.2 first and enable this version fresh
```

With `clusters` set and leaving out `local`, it's refused too, as `clusters` now places Loki itself. Add `local`, or
leave `clusters` out, to keep Loki on the hub.

The checks stop the upgrade at `migrate-pre`, changing nothing, and name what they found: a vector `Config` with its
Application, or an object named `loki` that isn't 0.3.2's. Fix what they name: the check runs again, with Kubernetes'
backoff, and the upgrade carries on. After a few minutes of refusals the addon's workflow gives up, so run the upgrade
again once it's fixed. The reason is in the Job's log:

```shell
kubectl -n vela-system logs -l app.oam.dev/name=addon-loki,batch.kubernetes.io/job-name --tail=3 --prefix
```

### What an upgrade runs

| Step | Phase | Does |
| --- | --- | --- |
| `detect-0x` | | Reports 0.3.2 while Loki's Deployment is still the 0.3.2 addon's |
| `installed-by-0x` | pre | Refuses while the Deployment, Service or ConfigMap `loki` isn't 0.3.2's |
| `vector-configs-0x` | pre | Refuses while any vector-controller `Config` remains, naming each with its Application |
| `clear-0x` | pre | Deletes 0.3.2's Deployment, Service and ConfigMap `loki`, for the chart to make again |

`clear-0x` can be switched off with `migration.clear-0x=false`, for a Loki you've cleared yourself.
