---
title: Kyverno
---

The kyverno addon installs [Kyverno](https://kyverno.io), the policy engine, from its own
[chart](https://github.com/kyverno/kyverno/tree/main/charts/kyverno). Kyverno sits in front of the API server as an
admission webhook and checks every object written against the policies in the cluster: it records what breaks them in
policy reports, warns whoever wrote it, or refuses it outright. It also checks that images are signed before they
run, and scans what's already in the cluster in the background.

Policies here are written in CEL, the language Kubernetes uses for its own admission policies, as the
`policies.kyverno.io` kinds. The addon's definitions are the `v1alpha1` API line of the `kyverno` crate, so an
Application names each one in full, as `kyverno/v1alpha1/validating-policy`; the installed definition is
`kyverno-v1alpha1-validating-policy`. See [Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for
how a crate's definitions are named. Each has its own reference page, linked from the
[addon's overview](/addons/catalog/kyverno/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kyverno
```

This installs the kyverno chart `3.10.0`, which is Kyverno `1.20.0`, from `https://kyverno.github.io/kyverno` into
`kyverno`, on every cluster, or the ones `clusters` names. It runs Kyverno's four controllers: admission, background,
cleanup and reports. Check it is running:

```shell
vela status addon-kyverno -n vela-system
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.34 or later, the oldest Kyverno 1.20 supports.
`chartInstall=false` installs the definitions alone, for a cluster that already runs Kyverno some other way.

`version` takes an exact chart version, `3.7.0` or later, in major 3. Chart 3.N.p carries Kyverno 1.(N+10).p, so
3.7.0 is Kyverno 1.17.0, the first serving the `policies.kyverno.io/v1` kinds the definitions write. A range is
refused, since the CRDs come from one release. Going back to an older chart is refused, as its CRDs would drop
fields the policies in the cluster use.

### CRDs

Kyverno's 22 CRDs come to 5.6 MiB, past what Helm can keep in a release, and the chart puts them in its subcharts'
templates. So the chart installs without them, and a Job ahead of it applies them from Kyverno's GitHub release, with
server-side apply, on every install and upgrade. Each cluster needs to reach `github.com`, or a mirror with the same
layout named in `crdsURL`.

Disabling the addon leaves the CRDs, on every installer, so every policy stays in place, with nothing enforcing it
until Kyverno is back.

### What it leaves alone

Kyverno never checks `kube-system` or its own namespace. The addon adds `vela-system` through `excludeNamespaces`, so
a bad policy can't stop KubeVela, its addons or their workflows. KubeVela's ResourceTrackers belong to no namespace,
so no namespace exclusion reaches them, and a policy refusing one stops every Application; while `vela-system` is
listed, the addon tells Kyverno to leave them alone too.

Take `vela-system` out of the list and a policy can refuse KubeVela's own writes, the addon's included, and the way
back is to delete the policy by hand. Add namespaces of your own to the list rather than replacing it:

```shell
vela addon enable kyverno 'excludeNamespaces={vela-system,monitoring}'
```

The list doesn't reach a policy with `nativeAdmission` set: the API server runs that one itself.

### Pod Security Standards

`podSecurity.enabled=true` installs Kyverno's own kyverno-policies chart beside it, at the same version: the
Kubernetes Pod Security Standards as ValidatingPolicies, `baseline` by default or `restricted` with
`podSecurity.level`. They audit by default; `podSecurity.action=Enforce` refuses Pods that break them, so look at the
policy reports first.

```shell
vela addon enable kyverno podSecurity.enabled=true podSecurity.level=restricted
```

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later;
`installWith=argo` writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the
experimental registry, and the addon enables either dependency when it is missing; an older one already enabled is
refused. The addon waits until Flux or Argo CD has the chart running before it reports healthy.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/kyverno/parameters) page. A
parameter left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no
parameter, the hidden `values` parameter passes
[chart values](https://github.com/kyverno/kyverno/blob/kyverno-chart-3.10.0/charts/kyverno/values.yaml) as they are,
keyed by chart name: `values.kyverno`, and `values.kyverno-policies` with `podSecurity`. They override what the
parameters set. Nothing checks them, so use it at your own risk.

`replicas` sets each controller's replicas; with more than one, the chart adds PodDisruptionBudgets. Admission is
the one that matters: while no admission controller answers, every write a policy with `failurePolicy: Fail` covers
is refused. `resources` sizes the admission controller, the busiest of the four.

`monitoring=true` adds a ServiceMonitor for each controller, which needs the prometheus addon.

Already running Kyverno, from a `helm install`, your own Argo CD Application or a Flux HelmRelease?
[Already running kyverno?](/addons/catalog/kyverno/already-running) has what the addon does with it, what it
refuses, and how to hand it over.

## Writing a policy

A policy is a component like any other, so it lives in the Application it governs, or in a platform team's own.
This one refuses any Deployment in `shop` without a `team` label, and lets `orders`, which has none yet, through
until the end of January:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: require-team
      type: kyverno/v1alpha1/validating-policy
      properties:
        resources:
          - group: apps
            resource: deployments
        rules:
          - expression: "has(object.metadata.labels) && 'team' in object.metadata.labels"
            message: every Deployment needs a team label
        action: Deny
    - name: orders
      type: webservice
      properties:
        image: nginx:1.27
      traits:
        - type: kyverno/v1alpha1/policy-exception
          properties:
            policies:
              - name: require-team
            reason: orders predates the team label; tracked in SHOP-142
            expiresAt: "2027-01-31T00:00:00Z"
```

The policy is a NamespacedValidatingPolicy, so it covers `shop` alone. Start new policies on `action: Audit`, the
default, and read what they would have refused before you switch them to `Deny`:

```shell
kubectl -n shop get policyreports
```

### Exceptions

The exception only counts with `policyExceptions=true` on the addon, which is off by default: a platform team turns
it on when app teams may opt out of policies, and `exceptionNamespace` limits where exceptions count. Each exception
the trait makes reaches only its own component's objects, and goes in ahead of them, so `orders` gets through a
policy that is already in place.

```shell
vela addon enable kyverno policyExceptions=true
```

## Moving to Kyverno 1.20

Kyverno 1.20 (chart 3.10.0) no longer runs the older `kyverno.io` ClusterPolicy, Policy, CleanupPolicy,
ClusterCleanupPolicy or PolicyException, and refuses writes to them; the chart won't install while any exist. An
upgrade from an older chart to 3.10.0 or later is refused until you acknowledge `legacy-policies`, once they are moved
to the `policies.kyverno.io` kinds: see Kyverno's [migration guide](https://kyverno.io/docs/guides/migration-to-cel/).

## Disabling

```shell
vela addon disable kyverno
```

Disabling uninstalls Kyverno. Kyverno makes its webhook configurations itself, at run time, so the chart doesn't
remove them; the addon gives the ones covering your objects an owner it deletes on disable, so none is left refusing
writes with nothing behind it. It leaves, on every installer:

- Kyverno's CRDs, and every policy, exception and report in them. To remove them, and everything in them:

  ```shell
  kubectl get crd -o name | grep -E 'kyverno\.io|wgpolicyk8s\.io' | xargs kubectl delete
  ```

- On the vela installer, the webhook configurations for Kyverno's own kinds: exceptions, cleanup policies, global
  context entries and the cleanup TTL label. They only cover those kinds, so they get in the way of nothing but
  writing them. Flux and Argo CD stop Kyverno while it can still remove them, so it does. To remove them:

  ```shell
  kubectl delete validatingwebhookconfiguration,mutatingwebhookconfiguration -l webhook.kyverno.io/managed-by=kyverno
  ```

- The namespace. Once nothing else of yours is in it, on each cluster the addon ran on:

  ```shell
  kubectl delete namespace kyverno
  ```
