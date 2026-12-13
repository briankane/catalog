# Trivy Operator (experimental)

Installs [Trivy Operator](https://aquasecurity.github.io/trivy-operator/) from its own chart: it scans the workloads in
each cluster for vulnerabilities, exposed secrets and misconfigurations, and keeps the results as Kubernetes reports
beside them. It goes into `trivy-system`, on every cluster, or the ones `clusters` names.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable trivy-operator                      # the trivy-operator chart 0.39.0, Trivy Operator 0.37.0
vela addon enable trivy-operator server.storageSize=5Gi # with Trivy's built-in server holding the database
vela addon enable trivy-operator installWith=flux     # through a Flux HelmRelease; needs the fluxcd addon 4.0.0 or later
```

| Definition | Type | What it is |
| --- | --- | --- |
| `trivy-operator/v1alpha1/image-check` | Workflow step | Scans images before anything runs them, then fails or warns on findings at a severity |
| `trivy-operator/v1alpha1/scan-check` | Workflow step | Waits for the component's scan, then fails or warns on findings at a severity |
| `trivy-operator/v1alpha1/vulnerabilities` | Source | Another component's latest scan, with its images by digest, for promoting a clean image |
| `trivy-check` | Workflow step | 3.x's step, kept as it was and deprecated |

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `version` is an exact chart version from 0.25.0. The CRDs
come from the operator's repository through a Job and upgrade with it; disabling leaves them, with every report in
them. Upgrading from 3.1.2 uninstalls its Flux release first, with `migration.enabled=true`.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/trivy-operator/guide.
