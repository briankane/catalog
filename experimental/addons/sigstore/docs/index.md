---
title: Sigstore
---

The sigstore addon installs [policy-controller](https://docs.sigstore.dev/policy-controller/overview/), Sigstore's
admission controller for Kubernetes. It checks the images of every pod against the image policies you write: signed
by a key you hold, or keyless, by a CI identity such as a GitHub Actions workflow, logged in Sigstore's transparency
log. An image without the signatures, or the attestations, its policy asks for never starts.

The definitions are the `v1alpha1` API line of the `sigstore` crate, so an Application names each one in full, as
`sigstore/v1alpha1/image-policy`; the installed definition is `sigstore-v1alpha1-image-policy`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named.

| Definition | Type | What it does |
| --- | --- | --- |
| `sigstore/v1alpha1/image-policy` | Component | Which images need which signatures and attestations. vela-system only |
| `sigstore/v1alpha1/trust-root` | Component | Trusts a TUF mirror, a TUF repository copied in, or a private Sigstore's keys. vela-system only |
| `sigstore/v1alpha1/signed-images` | Trait | Opts a workload into an image policy that applies to opted-in workloads |
| `sigstore/v1alpha1/verify` | Workflow step | Checks images against an image policy before anything deploys |
| `sigstore-require-signed-images` | Policy | Gives every component of an Application the `signed-images` trait. With `appPolicy=true` |

## Install

The addon is in the catalog's experimental registry, which the first command below adds:

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable sigstore
```

This installs the `policy-controller` chart `0.10.8` in `cosign-system`, with the controller at `v0.15.1`, pinned by
digest. The chart ships `v0.13.1`, which predates cosign v3's signatures and the public TUF root's delegations, so the
addon pairs each chart version it supports with the controller it runs, and refuses a chart version it hasn't paired.
Check it's running:

```shell
vela status addon-sigstore -n vela-system
```

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. It prints a note when enabled: if Kyverno or
another admission controller already verifies image signatures on the cluster, both now check the same images, so keep
one.

### What's checked

Enabling the addon changes nothing on its own. policy-controller checks a pod only when its namespace is in scope and
an image policy names one of its images:

| Parameter | Default | What it decides |
| --- | --- | --- |
| `scope` | `allNamespaces` | which namespaces are in scope: every one but the excluded, or only those labelled `policy.sigstore.dev/include=true` |
| `excludeNamespaces` | none | namespaces never in scope, beside the system ones |
| `noMatch` | `allow` | an image no policy names: `allow` admits it, `warn` admits it with a warning, `deny` refuses it |
| `failurePolicy` | `Fail` | a pod in scope when the webhook can't answer: `Fail` refuses it, `Ignore` admits it unchecked |

`kube-system`, `kube-public`, `kube-node-lease`, `vela-system` and `cosign-system` are never in scope, and nothing
removes them, so KubeVela and the controller itself always start. A namespace labelled `policy.sigstore.dev/exclude`
is skipped too. See [Scope](/addons/catalog/sigstore/scope) for choosing between the two models and for rolling a
policy out in `warn` mode first.

### When the webhook is down

With `failurePolicy=Fail`, pods in scope can't be created while no webhook pod answers: that is what makes the check a
guarantee. So the webhook runs two replicas, spread across nodes, with a PodDisruptionBudget keeping one through a
drain; `highAvailability=false` turns that off to run one. Pods that are already running keep running, and the system
namespaces never wait on it. If the webhook is gone for good and you need pods back first:

```shell
kubectl delete validatingwebhookconfiguration policy.sigstore.dev validating.clusterimagepolicy.sigstore.dev
kubectl delete mutatingwebhookconfiguration policy.sigstore.dev defaulting.clusterimagepolicy.sigstore.dev
```

The addon puts them back on its next reconcile.

### Tags become digests

The webhook rewrites each image it admits from its tag to the digest it checked, so the pod runs what was verified,
not whatever the tag points at later. A Deployment you wrote as `ghcr.io/acme/api:1.4.0` holds
`ghcr.io/acme/api:1.4.0@sha256:...` in the cluster. When the tag moves, the next apply rolls the pods out onto the new
digest, checked again.

It resolves every image in scope this way, including images no policy names, so the webhook must reach each registry
the pods pull from, within `timeoutSeconds`; an image given by digest needs no lookup. For `*.ecr.aws` registries it
asks AWS for credentials first, which off AWS waits until the API server gives up, so the addon turns AWS's instance
metadata lookup off. On EC2 nodes whose role pulls private ECR images, set `ecrNodeCredentials=true`; IRSA and EKS Pod
Identity work either way.

### Private registries

The webhook reads signatures from the registry the image is in, with the pod's `imagePullSecrets`. A registry with its
own CA needs it: put the CA in a ConfigMap in `cosign-system` and name it in `registryCA`. An air-gapped cluster needs
a trust root as well; see [Air-gapped clusters](/addons/catalog/sigstore/air-gapped).

### Clusters

`clusters` installs policy-controller on each cluster named, each its own webhook. An image policy goes to the
clusters of the Application that holds it, so write its topology to match.

### Parameters

| Parameter | Default | What it does |
| --- | --- | --- |
| `version` | `0.10.8` | the chart version, exact |
| `replicas` | `2` | webhook replicas |
| `highAvailability` | `true` | PodDisruptionBudget and spreading; needs 2 replicas |
| `timeoutSeconds` | `10` | how long the API server waits for the webhook, 1 to 30 |
| `appPolicy` | `false` | installs `sigstore-require-signed-images` |
| `monitoring` | `false` | a ServiceMonitor for the webhook's metrics |
| `ecrNodeCredentials` | `false` | let the webhook read the node's AWS role, for private ECR on EC2 |
| `resources`, `tolerations`, `nodeSelector`, `affinity`, `priorityClassName` | the chart's | where the webhook runs |
| `imageRegistry`, `imagePullSecrets` | none | pull the controller from a mirror |

`values` passes chart values through, over the addon's. It refuses the values the addon owns: the webhook's
`namespaceSelector` and image, the webhook names, and `installCRDs`.

## Writing an image policy

An image policy is a component in an Application in `vela-system`, since a ClusterImagePolicy applies to every
namespace in scope. This one admits KubeVela's own controller only when KubeVela's release workflow signed it:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: image-policies
  namespace: vela-system
spec:
  components:
    - name: kubevela-images
      type: sigstore/v1alpha1/image-policy
      properties:
        images:
          - docker.io/oamdev/vela-core**
        verify:
          keyless:
            issuer: https://token.actions.githubusercontent.com
            subjectRegExp: ^https://github.com/kubevela/kubevela/\.github/workflows/registry\.yml@refs/tags/v.*$
```

`verify` takes one of `keyless`, `key` (a public key inline, a Secret in `cosign-system` holding one, or a KMS key),
`allow` or `deny`. A private key is refused wherever it's given: only the public half belongs on the cluster.
`attestations` asks for signed attestations too, such as an SBOM, checked by CUE or Rego. The component's status says
what it enforces, and why policy-controller didn't accept it if it didn't.

## Opting a workload in

A policy with `appliesTo: opted-in` checks only workloads labelled for it. The `signed-images` trait adds the label,
so an application team opts in with no access to the policy itself:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: payments
  namespace: payments
spec:
  components:
    - name: api
      type: webservice
      properties:
        image: ghcr.io/acme/payments-api:1.4.0
      traits:
        - type: sigstore/v1alpha1/signed-images
          properties:
            policy: platform-signed
```

With `appPolicy=true`, the addon installs the `sigstore-require-signed-images` policy, which gives every component of
an Application that lists it the trait, after its own traits. It is an application-scoped policy, so it needs
KubeVela's `EnableApplicationScopedPolicies` feature gate, off by default in 1.12:

```shell
helm upgrade kubevela kubevela/vela-core -n vela-system --reuse-values --set featureGates.enableApplicationScopedPolicies=true
```

## Checking before deploying

The admission check refuses a pod at creation, after the Application has applied its Deployment. The `verify`
workflow step checks first, so a release with an unsigned image fails its workflow before anything changes:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: payments
  namespace: payments
spec:
  components:
    - name: api
      type: webservice
      properties:
        image: ghcr.io/acme/payments-api:1.4.0
  workflow:
    steps:
      - name: signed
        type: sigstore/v1alpha1/verify
        properties:
          images:
            - ghcr.io/acme/payments-api:1.4.0
          policy: platform-signed
      - name: deploy
        type: deploy
```

The step runs policy-controller's own tester, the same checks as the webhook, in a Job in the Application's namespace,
downloaded from the controller's release and checked against its published checksum; `testerURL` points it at a
mirror. When an image doesn't pass, the step fails, naming the Job whose log says why. It checks keyless and inline-key
policies: a key in a Secret or a KMS is the webhook's alone, and the policy must name the images, as the tester
refuses an image it doesn't.

The Job reads the policy, and its trust root, as its namespace's default ServiceAccount, so the addon lets every
ServiceAccount get an image policy and a trust root by name. Both hold public trust material only.

## Disabling

```shell
vela addon disable sigstore
```

Disabling deletes the CRDs, and every image policy and trust root with them, so the addon refuses to go while any
exist. `vela addon disable` itself refuses while an Application uses the definitions; past that, KubeVela keeps the
addon's Application deleting, with nothing removed, and its status says what's left:

```text
failed to delete resource /ConfigMap/local/cosign-system/sigstore-in-use: configmaps "sigstore-in-use" is forbidden:
ValidatingAdmissionPolicy 'sigstore-in-use-clusterimagepolicies' with binding 'sigstore-in-use-clusterimagepolicies'
denied request: ClusterImagePolicy kubevela-images exists: the sigstore addon still enforces it ...
```

Delete the Applications holding the policies, or the policies themselves, and the disable finishes on its own once
KubeVela next retries, which can take a few minutes. The chart's release then goes in one uninstall: the webhooks, the
controller and the CRDs together, and `cosign-system` after them. Unlike most addons, the CRDs don't stay: the
ClusterImagePolicy CRD converts between versions through the controller's webhook, so left behind it would fail every
read.

## Already running policy-controller?

See [Already running sigstore?](/addons/catalog/sigstore/already-running) for how the addon takes on an install it
didn't make.
