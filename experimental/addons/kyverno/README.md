# Kyverno (experimental)

Installs [Kyverno](https://kyverno.io), the policy engine, from its own chart: it checks every object written to the
cluster against policies written in CEL, auditing or refusing what breaks them, verifies image signatures, and reports
what it finds per resource. It goes into `kyverno`, on every cluster, or the ones `clusters` names.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kyverno                          # the kyverno chart 3.10.0, Kyverno 1.20.0
vela addon enable kyverno podSecurity.enabled=true # plus the Pod Security Standards, audited
vela addon enable kyverno installWith=flux         # through a Flux HelmRelease; needs the fluxcd addon 4.0.0 or later
```

No policy reaches `vela-system`, or KubeVela's ResourceTrackers, unless `excludeNamespaces` says otherwise, so a
bad policy can't stop KubeVela or an addon.

| Definition | Type | What it is |
| --- | --- | --- |
| `kyverno/v1alpha1/validating-policy` | Component | CEL rules objects must pass, audited, warned about or refused |
| `kyverno/v1alpha1/image-policy` | Component | Images that must be signed, keyless or by key, pinned to their digest |
| `kyverno/v1alpha1/policy-exception` | Trait | Lets the component's own objects through named policies, with a reason |

Needs KubeVela 1.12 or later and Kubernetes 1.34 or later. `version` is an exact chart version from 3.7.0 (Kyverno
1.17.0, the first serving `policies.kyverno.io/v1`). Kyverno's CRDs come from its GitHub release through a Job and
upgrade with it; disabling leaves them, with every policy in them.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/kyverno/guide.
