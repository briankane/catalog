---
title: Canary upgrades
---

Istio runs each minor as a revision named for it: Istio 1.31 is revision `1-31`, with its control plane in
`istiod-1-31`. A patch upgrades its revision in place. A new minor never does: it goes in beside the old one as a
canary, workloads move across a few at a time, and the two swap places. At any point, going back is the same move the
other way.

This is Istio's own [canary upgrade](https://istio.io/latest/docs/setup/upgrade/canary/), driven by two addon
parameters, `version` and `canaryVersion`, and two revision tags, `default` and `canary`, which the addon points at
whichever revision each parameter names.

## Why not in place

The revision is in the names of istiod's Deployment, Service and webhooks, and running workloads reach the control
plane by those names. Moving a revision to a new minor in place would rename all of them under running pods, which
then lose their control plane until restarted. So the addon refuses a new minor in `version` unless it was the canary:

```
Istio 1.31 moves to 1.32 through a canary, never in place: set canaryVersion=1.32.1 and keep version=1.31.5,
move workloads to revision canary, then swap the two.
```

## The three steps

Say Istio 1.31.5 runs, and 1.32.1 is out.

**1. Add the canary.**

```shell
vela addon upgrade istio version=1.31.5 canaryVersion=1.32.1
```

A second control plane, `istiod-1-32`, starts beside `istiod-1-31`, tagged `canary`. Istio's CRDs move to 1.32's
first, since they only ever move forwards. Nothing else changes: every workload stays on `1-31`.

```shell
istioctl tag list
# TAG     REVISION NAMESPACES
# canary  1-32
# default 1-31
```

**2. Move workloads, one at a time.** In sidecar mode, give a component's mesh trait `revision: canary`, or label a
namespace `istio.io/rev=canary` (with no `istio-injection` label), and restart it: its new pods get 1.32's sidecar.
Watch it, and move the next. In ambient mode, workloads have no sidecar to move: what moves is ztunnel, at the swap,
and any waypoint you set to `revision: canary` first.

**3. Swap.**

```shell
vela addon upgrade istio version=1.32.1 canaryVersion=1.31.5
```

`default` now points at `1-32`, and `canary` at `1-31`. Base, the CNI agent and ztunnel move to 1.32 with `version`,
talking to `istiod-1-32`. Workloads still on `1-31` keep it until they restart, so restart what's left, and anything
you labelled `canary` back to `default`.

In ambient mode, ztunnel upgrades in place at the swap, one node at a time, and each node's ambient traffic drops
briefly while its ztunnel pod is replaced. Istio has no way round that yet; do it when a blip is acceptable.

**Then clear the canary.** `vela addon upgrade` keeps every parameter you don't name, so it can't clear one: run
`vela addon enable` with the parameters you want, `canaryVersion` left out (in VelaUX, empty the field and upgrade).

```shell
vela addon enable istio version=1.32.1
```

This uninstalls `istiod-1-31`. It's refused while any pod still runs on `1-31`, or any namespace is labelled
`istio.io/rev=1-31` or `istio.io/rev=canary`, naming where, since those pods would lose their control plane and the
namespaces' new pods would get no sidecar:

```
cluster local still runs 3 pods on Istio revision 1-31 (in orders, shop), which is going: move their workloads to
the revision that stays (the mesh trait's revision default, or no istio.io/rev=canary on the namespace) and restart
them, such as kubectl rollout restart deployment -n shop, then upgrade again
```

## Rolling back

Before the swap, clear `canaryVersion` (once nothing runs on the canary), with `vela addon enable istio
version=1.31.5`. After it, swap back:

```shell
vela addon upgrade istio version=1.31.5 canaryVersion=1.32.1
```

## What the addon checks

| You set | The addon |
| --- | --- |
| `version` to another patch of the same minor | upgrades the revision in place |
| `version` to another minor, which wasn't the canary | refuses, naming the canary route |
| `canaryVersion` in `version`'s own minor | refuses: a patch upgrades in place |
| `canaryVersion` with a range in `version` | refuses: a canary needs one exact release beside it |
| `canaryVersion` cleared or moved to another minor | checks nothing runs on its revision first, on every cluster |

A step refused shows as not healthy in `vela status addon-istio -n vela-system`; the message is on the `istio-check`
step. Fix what it names and upgrade again with the same parameters.
