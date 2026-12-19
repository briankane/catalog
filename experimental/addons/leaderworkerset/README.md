# leaderworkerset

Installs [LeaderWorkerSet](https://lws.sigs.k8s.io/) `1.1.0`, which runs pods in groups, a leader and its workers,
started, scaled, updated and replaced as one unit: a model served across several nodes, or llm-d's multi-node and
prefill/decode pools. Applications write the groups with the addon's `leaderworkerset/v1alpha1/leader-worker-set`
component.

It needs KubeVela 1.12 or later and Kubernetes 1.34 or later.

## Install

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable leaderworkerset
```

It installs on the hub alone by default, in `lws-system`; name other clusters with `--clusters`. A Job applies the
CRDs from the release ahead of the chart, so they upgrade with the addon.

## Disable

```shell
vela addon disable leaderworkerset
```

Refused while an Application uses the component, or an addon that depends on this one is enabled. LeaderWorkerSets
written by hand aren't seen: delete them first. The CRDs are left behind. See the
[guide](https://kubevela.io/addons/catalog/leaderworkerset/guide) for the details.
