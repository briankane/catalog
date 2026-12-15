---
title: Gatekeeper
---

The gatekeeper addon installs [OPA Gatekeeper](https://open-policy-agent.github.io/gatekeeper/website/), the policy
controller, from its own [chart](https://github.com/open-policy-agent/gatekeeper/tree/master/charts/gatekeeper).
Gatekeeper sits in front of the API server as an admission webhook and checks every object written against the
constraints in the cluster: it refuses what breaks them, warns whoever wrote it, or lets it through and reports it.
Its audit checks what is already in the cluster against them too, every 60 seconds.

A policy comes in two parts. A ConstraintTemplate holds the logic, in Rego or in CEL, and makes a kind of constraint;
a constraint of that kind says where the policy holds and with what parameters. The
[gatekeeper-library](https://open-policy-agent.github.io/gatekeeper-library/website/) has 49 templates ready to use,
and the addon carries them all: it installs the ones you pick, and has a component for each, which writes its
constraint with the template's parameters as a form.

The addon's definitions are the `v1alpha1` API line of the `gatekeeper` crate, so an Application names each one in
full, as `gatekeeper/v1alpha1/labels`; the installed definition is `gatekeeper-v1alpha1-labels`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each
has its own reference page, linked from the [addon's overview](/addons/catalog/gatekeeper/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable gatekeeper
```

This installs the gatekeeper chart `3.24.0`, which is Gatekeeper `3.24.0`, from
`https://open-policy-agent.github.io/gatekeeper/charts` into `gatekeeper-system`, on every cluster, or the ones
`clusters` names. It runs the controller manager, which answers the webhook, with 3 replicas, and audit with one.
Check it is running:

```shell
vela status addon-gatekeeper -n vela-system
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.33 or later. `chartInstall=false` installs the definitions
alone, for a cluster that already runs Gatekeeper some other way.

`version` takes an exact chart version, `3.23.0` or later, in major 3; a minor newer than the addon knows is refused,
since its CRDs may differ. A range is refused, since the CRDs come from one release. Going back to an older chart is
refused, as its CRDs would drop fields the objects in the cluster use.

`replicas` is 3 because the controller manager is in the path of every write a constraint matches. On a dev cluster,
`replicas=1` is enough; the addon then lets the chart's PodDisruptionBudget allow a drain.

### CRDs

Gatekeeper's 18 CRDs (17 before 3.24) come from its GitHub release through a Job, which applies them with server-side
apply ahead of the chart, on every install and upgrade, so an upgrade brings new fields and kinds too. Each cluster
needs to reach `raw.githubusercontent.com`, or a mirror with the same layout named in `crdsURL`.

Disabling the addon leaves the CRDs, on every installer, so the Config and any mutators stay in place.

### Library templates

`library.templates` installs templates from the gatekeeper-library by name, the kind of their constraint in lower
case. `library.bundles` installs a set at once: `pod-security-baseline` holds the 12 templates for the Pod Security
Standards' Baseline level, `pod-security-restricted` the 15 for Restricted. No template is installed by default.

```shell
vela addon enable gatekeeper 'library.templates={k8srequiredlabels,k8sallowedrepos}'
vela addon enable gatekeeper 'library.bundles={pod-security-baseline}'
```

Each template is compiled into every Gatekeeper pod, so pick the ones you use. The addon owns them: dropping one, or
disabling the addon, deletes it, and with it every constraint of its kind, whichever Application made them.

Each library template has a component, named for what it checks, such as `gatekeeper/v1alpha1/labels` for
`K8sRequiredLabels` and `gatekeeper/v1alpha1/allow-repos` for `K8sAllowedRepos`. Its description names the template
the addon has to install for it. A component whose template isn't installed fails its workflow step with `no matches
for kind`, naming the constraint's kind: add the template to `library.templates` and the step goes through on its
next try.

The library is copied into the addon at one commit of gatekeeper-library, so a template's behaviour only changes with
an addon release.

### What it leaves alone

Gatekeeper never checks its own namespace. The addon adds `kube-system` and `vela-system` through
`excludeNamespaces`, so a constraint can't stop Kubernetes, KubeVela, its addons or their workflows. The API server
never sends those namespaces' writes to Gatekeeper, and audit skips them. KubeVela's ResourceTrackers belong to no
namespace, so no namespace exclusion reaches them, and a constraint refusing one would stop every Application; the
addon always tells the API server to leave them out.

Add namespaces of your own to the list rather than replacing it:

```shell
vela addon enable gatekeeper 'excludeNamespaces={kube-system,vela-system,monitoring}'
```

Take `vela-system` out of the list and a constraint can refuse KubeVela's own writes, the addon's included, and the
way back is to delete the constraint by hand.

### While Gatekeeper is down

`failurePolicy` decides what happens to a write a constraint matches while no Gatekeeper pod answers. `Ignore`, the
default, lets it through, and the next audit reports what broke a constraint. `Fail` refuses every write Gatekeeper
would see, in every namespace it checks, until it is back.

Two things hold either way:

- A CEL template's ValidatingAdmissionPolicy is enforced by the API server itself, so its constraints refuse writes
  whether Gatekeeper is running or not.
- Gatekeeper's own webhook refusing the `admission.gatekeeper.sh/ignore` namespace label is set to fail, so creating
  or updating a namespace is refused while Gatekeeper is down. That keeps anyone from exempting a namespace during an
  outage. It's why `replicas` is 3.

### Mutation

Gatekeeper's mutating webhook is off: it would sit in the path of every write, and KubeVela's traits already patch
what it deploys. `mutation=true` turns it on, for Assign, AssignMetadata, AssignImage and ModifySet objects you write
yourself.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later;
`installWith=argo` writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the
experimental registry, and the addon enables either dependency when it is missing; an older one already enabled is
refused. The addon waits until Flux or Argo CD has the chart running before it reports healthy. Gatekeeper writes its
webhooks' certificate itself, and the Argo CD Application ignores that, so it stays Synced.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/gatekeeper/parameters) page. A
parameter left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no
parameter, the hidden `values` parameter passes
[chart values](https://github.com/open-policy-agent/gatekeeper/blob/v3.24.0/charts/gatekeeper/values.yaml) as they
are, keyed by chart name, `values.gatekeeper`. They override what the parameters set. Nothing checks them, so use it
at your own risk.

`vela addon upgrade` keeps the parameters you set before and changes only the ones you give, so to go back to a
default, give it again, as in `failurePolicy=Ignore`.

`sync` lists the kinds Gatekeeper copies into its cache, for templates that compare an object with others in the
cluster: `unique-host` needs Ingresses, `unique-sel` Services.

`monitoring=true` adds a PodMonitor for the controller manager's and audit's metrics, which needs the prometheus
addon.

Already running Gatekeeper, from a `helm install`, your own Argo CD Application or a Flux HelmRelease?
[Already running gatekeeper?](/addons/catalog/gatekeeper/already-running) has what the addon does with it, what it
refuses, and how to hand it over.

## Writing a policy

A constraint is a component like any other. Constraints are cluster scoped and hold everywhere Gatekeeper checks
unless `match` narrows them, so they belong in a platform team's own Application, out of reach of app teams. This one
refuses any Deployment in `shop` without a `team` label, with the addon enabled with
`library.templates={k8srequiredlabels}`:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: platform-policies
  namespace: platform
spec:
  components:
    - name: platform-require-team
      type: gatekeeper/v1alpha1/labels
      properties:
        match:
          kinds:
            - apiGroups:
                - apps
              kinds:
                - Deployment
          namespaces:
            - shop
        labels:
          - key: team
        message: every Deployment in shop needs a team label
```

The constraint is named the component, so prefix it with something of your own: two Applications can't both make one.
The component reports what Gatekeeper is doing with it, such as `Denying; the last audit found 0 violations`, with
the kind, the action, the count and the first violation in its details.

A shop Application whose Deployment has no `team` label then fails its workflow step with the template's message:

```
deployments.apps "cart" is forbidden: ValidatingAdmissionPolicy 'gatekeeper-k8srequiredlabels' with binding
'gatekeeper-k8srequiredlabels-platform-require-team' denied request: missing required label, requires all of: team
```

Start new constraints on `enforcementAction: dryrun`, which refuses nothing, and read what they would have refused
before you switch them to `deny`:

```shell
kubectl get k8srequiredlabels platform-require-team -o jsonpath='{.status.violations}'
```

For a policy of your own, `gatekeeper/v1alpha1/policy` makes the template, in CEL or Rego, and
`gatekeeper/v1alpha1/constraint` a constraint of any kind; their pages have an example of each.

## Disabling

```shell
vela addon disable gatekeeper
```

Disabling is refused while an Application still uses one of the addon's definitions: delete those first. It uninstalls
Gatekeeper and its webhooks, and deletes the library templates it installed, with their constraints. It leaves, on
every installer:

- Gatekeeper's CRDs, and the Config in them. To remove them:

  ```shell
  kubectl delete crd -l gatekeeper.sh/system=yes
  ```

- Templates and constraints you wrote yourself, with kubectl or Helm, and the CRDs Gatekeeper made for them. A CEL
  template left behind keeps refusing writes through its ValidatingAdmissionPolicy with no Gatekeeper running, so
  delete those templates too:

  ```shell
  kubectl delete constrainttemplates --all
  ```

- The namespace. Once nothing else of yours is in it, on each cluster the addon ran on:

  ```shell
  kubectl delete namespace gatekeeper-system
  ```
