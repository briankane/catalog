# Gatekeeper (experimental)

Installs [OPA Gatekeeper](https://open-policy-agent.github.io/gatekeeper/website/), the policy controller, from its own
chart: it checks every object written to the cluster against constraints made from ConstraintTemplates, written in
Rego or CEL, refusing, warning about or reporting what breaks them, and audits what is already there. It goes into
`gatekeeper-system`, on every cluster, or the ones `clusters` names.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable gatekeeper                                          # the gatekeeper chart 3.24.0, Gatekeeper 3.24.0
vela addon enable gatekeeper 'library.templates={k8srequiredlabels}'  # plus a template from the gatekeeper-library
vela addon enable gatekeeper installWith=flux                         # through a Flux HelmRelease; needs the fluxcd addon 4.0.0 or later
```

No constraint reaches `kube-system`, `vela-system`, or KubeVela's ResourceTrackers, unless `excludeNamespaces` says
otherwise, so a bad constraint can't stop KubeVela or an addon.

| Definition | Type | What it is |
| --- | --- | --- |
| `gatekeeper/v1alpha1/policy` | Component | A ConstraintTemplate of your own, in CEL or Rego |
| `gatekeeper/v1alpha1/constraint` | Component | A constraint of any template's kind, its parameters as written |
| `gatekeeper/v1alpha1/<name>` | Component | One per gatekeeper-library template, such as `labels` for K8sRequiredLabels: its constraint, its parameters as a form |

The library's 49 templates are copied in from gatekeeper-library at one commit; `library.templates` and
`library.bundles` (the Pod Security Standards' Baseline and Restricted levels) install the ones you pick, and none by
default. `hack/sync-library.py` regenerates them, and the components, from `hack/library-names.yaml`.

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `version` is an exact chart version from 3.23.0.
Gatekeeper's CRDs come from its GitHub release through a Job and upgrade with it; disabling leaves them.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/gatekeeper/guide.
