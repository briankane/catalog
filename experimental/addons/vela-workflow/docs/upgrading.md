---
title: Upgrading
---

## Upgrading from 0.7.3

The vela-workflow addon up to 0.7.3 applied the controller's manifests itself, without a chart, and ran controller
0.7.2. 1.0.0 installs the vela-workflow chart, 0.8.1 by default, and takes 0.7.3's install over in place: the same
Deployment, ServiceAccount and access, upgraded by the chart, so every WorkflowRun stays where it is and a run suspended
before the upgrade resumes after it.

```shell
vela addon upgrade vela-workflow migration.enabled=true
```

In VelaUX, switch on **Run Migrations** under **Upgrade** and choose **Upgrade**. Without it, the upgrade is refused
before anything changes:

```
upgrading from vela-workflow 0.7, which applied the controller's manifests itself: the chart can't install over them.
Set migration.enabled=true for the addon to take them over in place, keeping every WorkflowRun, or disable 0.7 first
and enable this version fresh
```

### What changes

| | 0.7.3 | 1.0.0 |
| --- | --- | --- |
| Controller | 0.7.2, applied by the addon | 0.8.1, from the vela-workflow chart |
| `WorkflowRun` CRD | without `forEach` | the chart's, with `forEach` and the rest of 0.8 |
| Step definitions | the addon's four, KubeVela's left alone | the addon's four, updated; the chart's `apply-job` added; KubeVela's left alone |
| Admission webhook | none | the chart's, refusing a malformed run when it's created |
| Parameters | `image`, `version`, `resources`, the backoffs and a few more | the same names, plus [the chart's own](/addons/catalog/vela-workflow/parameters); `kubeQPS` and `kubeBurst` default to the chart's 500 and 1000, up from 50 and 100, unless you set them |

The four steps keep their parameters, so runs and pipelines that use them need no change. `read-app` and `apply-app`
now leave `namespace` optional in VelaUX's form, still defaulting to the run's, and `addon-operation` runs vela CLI
1.12 by default, as 0.7.3's 1.7 can't read an addon written for KubeVela 1.12. `chat-gpt` is deprecated: it still
runs, and a `request` step with the key in a Secret header does the same job.

### What an upgrade runs

1. `installed-by-0x` checks the install is as 0.7.3 made it: its Deployment, ServiceAccount, leader-election Role and
   RoleBinding, and the ClusterRoleBinding to `cluster-admin`, all labelled for `addon-vela-workflow`.
2. `takeover-0x` hands those five objects to the chart's release, `vela-workflow`, by giving them Helm's label and
   annotations. Marking the ClusterRoleBinding needs `bind` on `cluster-admin`, which the step's Job is granted for
   that one ClusterRole and nothing else.
3. The CRDs Job applies 0.8.1's `WorkflowRun` CRD over 0.7.3's.
4. The chart upgrades the objects it now owns in place, and the controller rolls to 0.8.1.

The steps run as Jobs of `ghcr.io/kubevela/addon-migrate` in `vela-system`. Where clusters can't pull from ghcr.io,
point `migration.image` at a mirror's copy. The chart names the controller's objects after its release, and 0.7.3
named them `vela-workflow`, so the upgrade keeps that release name and refuses a `releaseName`.

While the controller restarts, runs wait, and admission isn't checked until the chart's webhook is up, usually under a
minute. Nothing a run has done is lost: it picks up from its last step.

### When the upgrade is refused

When the install doesn't look as 0.7.3 made it (an object missing, or one labelled for something else),
`installed-by-0x` stops the upgrade before the takeover, changing nothing, and names what it found:

```
vela-workflow 0.7's install in vela-system isn't as the addon made it, so the chart can't take it over safely:
Deployment vela-workflow is missing. Re-enable 0.7 to put them back and upgrade again, or disable 0.7 and enable this
version fresh
```

`vela status addon-vela-workflow -n vela-system` shows the step as not healthy; the reason is in the Job's log:

```shell
kubectl -n vela-system logs -l app.oam.dev/name=addon-vela-workflow,batch.kubernetes.io/job-name --tail=3 --prefix
```

`version` was the controller's image tag on 0.7.3 and is the chart's now; chart and controller share their version.
If you set it on 0.7.3, the upgrade refuses the 0.7 line, as the chart starts at 0.8, and you add `version=0.8.1` to the
command:

```
version 0.7.2 is the 0.7 controller, which the old addon ran: set version=0.8.1 for this one, or leave it out
```

### If it fails part-way

A failure after the takeover started (the chart failing to pull, say) leaves the Deployment, the CRD and every run in
place. Fix the cause and run the upgrade again: the takeover sees what it already marked and carries on.
