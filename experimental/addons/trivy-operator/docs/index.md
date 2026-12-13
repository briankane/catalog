---
title: Trivy Operator
---

The trivy-operator addon installs [Trivy Operator](https://aquasecurity.github.io/trivy-operator/), Aqua Security's
Kubernetes-native face of the Trivy scanner, from its own
[chart](https://github.com/aquasecurity/trivy-operator/tree/v0.37.0/deploy/helm). The operator watches the workloads
in its cluster and scans each one as it changes: the images for known vulnerabilities and for secrets baked into them,
the workload's configuration, the RBAC in the cluster, and the nodes against the CIS benchmarks. It keeps what it finds
as Kubernetes objects, a report per workload and container, so you read them with `kubectl`, in VelaUX's resource
tree, or from Prometheus.

The addon gives KubeVela two ways to act on those reports. A workflow step, `scan-check`, holds a deploy until the
component's images are scanned and fails it on what's found. A source, `vulnerabilities`, hands another Application
the latest scan of a component, so production can take staging's image only once it's clean. Both are the `v1alpha1`
API line of the `trivy-operator` crate, so an Application names each in full, as
`trivy-operator/v1alpha1/scan-check`; the installed definition is `trivy-operator-v1alpha1-scan-check`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/trivy-operator/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable trivy-operator
```

This installs the trivy-operator chart `0.39.0`, which is Trivy Operator `0.37.0`, from
`https://aquasecurity.github.io/helm-charts` into `trivy-system`, on every cluster, or the ones `clusters` names. Each
cluster's operator scans the workloads of its own cluster, so one per cluster is the usual shape. Check it's running:

```shell
vela status addon-trivy-operator -n vela-system
```

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later: Trivy Operator publishes no support matrix, and
tests on Kubernetes 1.34, so the floor is KubeVela's own. `chartInstall=false` installs the definitions alone, for
clusters that already run Trivy Operator some other way.

`version` takes an exact chart version, `0.25.0` or later. The chart is numbered apart from the operator: chart 0.N.p
runs Trivy Operator 0.(N-2).p, so `0.39.0` is `0.37.0`. A range is refused, since the CRDs come from one release.
Moving to any newer chart is allowed, skipping minors included, and Trivy Operator advises keeping up; going back to an
older one is refused, as its CRDs would drop fields the reports in the cluster hold.

The operator downloads Trivy's vulnerability database from `mirror.gcr.io` as it scans, so each cluster needs to reach
it, or a mirror named in `databaseRegistry`.

### CRDs

The chart keeps its 12 CRDs in `crds/`, which Helm installs once and never upgrades. So the chart installs without
them, and a Job ahead of it applies the release's CRDs from the
[trivy-operator repository](https://github.com/aquasecurity/trivy-operator/tree/v0.37.0/deploy/helm/crds) at the
operator's tag, with server-side apply, on every install and upgrade. Each cluster needs to reach
`raw.githubusercontent.com`, or a mirror with the same layout named in `crdsURL`.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later;
`installWith=argo` writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the
experimental registry, and the addon enables either dependency when it is missing; an older one already enabled is
refused. The addon waits until Flux or Argo CD has the chart running before it reports healthy.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/trivy-operator/parameters) page. A
parameter left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no
parameter, the hidden `values` parameter passes
[chart values](https://github.com/aquasecurity/trivy-operator/blob/v0.37.0/deploy/helm/values.yaml) as they are. They
override what the parameters set. Nothing checks them, so use it at your own risk.

The ones people reach for:

- `scanners` switches each kind of scan on or off. Kyverno's Pod Security policies and Trivy's config audit both look
  at how workloads are configured; with the kyverno addon enforcing those, `scanners.configAudit=false` saves the
  duplicate work.
- `minSeverity`, `ignoreUnfixed` (on by default, as the 3.x addon had it), `ignoreVulnerabilities`, `excludeImages`
  and `skipLabels` decide what gets reported at all. `skipLabels` pairs with KubeVela's `labels` trait, to keep a
  component out of the scans.
- `targetNamespaces` and `excludeNamespaces` decide where it looks. Both are lists; on the command line a list goes
  in braces, quoted so the shell leaves them alone: `vela addon enable trivy-operator 'targetNamespaces={shop,ml-team}'`.
- `rescanInterval` is how old a report gets before the operator scans the workload again.
- `server` runs Trivy's built-in server, one per cluster holding the database on a volume, rather than each scan Job
  downloading it. Worth it once a cluster runs more than a handful of workloads.
- `scanJobResources` sizes the scan Jobs, which are what fills a node while a cluster is being scanned. Each may
  use 1Gi of memory, where the chart allows 500M: Trivy's database download goes over 500M, and a Job killed for it
  isn't retried until the workload changes, so `scan-check` would wait on it for good. Lower it only with `server`
  on, which downloads the database once for the cluster.
- `scanJobTimeout` is how long a scan Job may run before the operator kills it, 5 minutes by default. A large image,
  such as a 2 GB AI or data science one, can take longer than that to pull and scan; `scan-check` fails, naming the
  Job, when one times out.
- `scanMode=filesystem` runs each scan Job on the workload's own node, from the workload's own image, which the node
  already holds, with Trivy copied in to scan its files as root, rather than Trivy pulling the image again from its
  registry. It suits large images: a 2.4 GB Ray image took about 3.5 minutes this way, against about 6 in the default
  `image` mode. The counts can differ between the modes, so compare two images scanned in the same one.

```shell
vela addon enable trivy-operator 'targetNamespaces={ml-team}' scanJobTimeout=20m scanMode=filesystem
```

Already running Trivy Operator, from a `helm install`, your own Argo CD Application or a Flux HelmRelease?
[Already running trivy-operator?](/addons/catalog/trivy-operator/already-running) has what the addon does with it,
what it refuses, and how to hand it over.

## Reading the reports

Reports sit beside what was scanned, in its namespace, and each carries the labels of the workload it's about. The
addon has the operator copy KubeVela's `app.oam.dev/name` and `app.oam.dev/component` onto them, so one Application's
reports are one query:

```shell
kubectl -n shop get vulnerabilityreports -l app.oam.dev/name=storefront -o wide
kubectl -n shop get exposedsecretreports,configauditreports -l app.oam.dev/name=storefront
```

In VelaUX, an Application's resource tree shows the reports under the ReplicaSet, StatefulSet or DaemonSet they're
about, beside its Pods, or under a Pod that another operator runs, such as a KubeRay RayCluster's. Compliance results are cluster-wide: `kubectl get clustercompliancereports -o wide` gives the
pass and fail counts for each spec in `compliance.specs`.

## Gating a deploy on the scan

[`scan-check`](/addons/catalog/trivy-operator/definitions/trivy-operator-v1alpha1-scan-check) goes after the deploy in
an Application's workflow. It waits until the operator has scanned every container of the component on each cluster
it landed on, then fails the workflow on vulnerabilities or exposed secrets at `failOn` or above, or with
`onFindings: warn`, lets it carry on and says what it found. Its `message` output is the findings as text, ready for a
`notification` step.

The image is already running by the time the scan has anything to say, as the operator scans what's deployed. What the
step stops is the rest of the workflow: the promotion, the next environment, the notification that it went out fine.

To stop an image before it runs at all,
[`image-check`](/addons/catalog/trivy-operator/definitions/trivy-operator-v1alpha1-image-check) goes ahead of the
deploy: it has the operator scan the images from a suspended CronJob that never runs, then fails the workflow on
findings at `failOn` or above, and deletes the CronJob. It needs the default `scanMode=image`, and the images pullable
from their registry, with `imagePullSecrets` for a private one.

## Promoting a clean image

The [`vulnerabilities`](/addons/catalog/trivy-operator/definitions/trivy-operator-v1alpha1-vulnerabilities) source
reads the latest scan of another Application's component: the counts, and each container's image by digest. A
production Application can take its image from staging's through it, and with `failOn` set, the source is refused
while staging's scan has findings at that severity or above, so production stays on the last revision it had.

A source reads the hub's reports only, as KubeVela's sources read the hub today, so the Application it reads must run
on the hub.

## Credentials

Trivy reads its few credentials, a GitHub token for its rate limit, a private database mirror's login and a Trivy
server token, from the Secret `trivy-operator-trivy-config` in the operator's namespace. The chart makes it empty;
with `existingSecret=true` it's yours to make, on each cluster, by hand, by GitOps or with the external-secrets addon:

```shell
kubectl -n trivy-system create secret generic trivy-operator-trivy-config \
  --from-literal=trivy.githubToken=<token>
```

Keep them out of `values` (`values.trivy.githubToken` and the like): KubeVela records each object it applies, Secret
data included, in the addon's ResourceTracker.

## Monitoring

`monitoring=true` adds a ServiceMonitor for the operator, which the prometheus addon scrapes. Each workload's findings
carry its Application and component, as `k8s_label_app_oam_dev_name` and `k8s_label_app_oam_dev_component`:

```promql
sum by (k8s_label_app_oam_dev_name) (trivy_image_vulnerabilities{severity="Critical"})
```

For a dashboard, the grafana-operator addon's
[`dashboard`](/addons/catalog/grafana-operator/definitions/grafana-operator-v1alpha1-dashboard) component takes
Trivy's own from grafana.com, number 17813:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: trivy-dashboard
  namespace: monitoring
spec:
  components:
    - name: trivy-operator
      type: grafana-operator/v1alpha1/dashboard
      properties:
        source:
          grafanaCom:
            id: 17813
```

## Upgrading from 3.x

The 3.x addon ran a 2022 Trivy Operator through the fluxcd addon. An upgrade uninstalls it and installs this one, with
`migration.enabled=true`: see [Upgrading](/addons/catalog/trivy-operator/upgrading).

## Disabling

```shell
vela addon disable trivy-operator
```

Disabling uninstalls the operator, on every installer. It leaves, on each cluster it ran on:

- The 12 CRDs, and every report in them. A workload's reports go with the workload, as it owns them; the
  cluster-wide ones stay. To remove them, and every report:

  ```shell
  kubectl get crd -o name | grep aquasecurity.github.io | xargs kubectl delete
  ```

- With `server` on, the Trivy server's volume claim, which holds the database:

  ```shell
  kubectl -n trivy-system delete pvc data-trivy-server-0
  ```

- Any scan Job that was running when the operator went, which nothing cleans up after:

  ```shell
  kubectl -n trivy-system delete jobs -l app.kubernetes.io/managed-by=trivy-operator
  ```

- The namespace. Once nothing else of yours is in it:

  ```shell
  kubectl delete namespace trivy-system
  ```
