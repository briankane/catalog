---
title: Scope
---

policy-controller checks a pod when two things hold: its namespace is in scope, and an image policy names one of its
images. The addon's parameters decide the first; the policies you write decide the second.

## Which namespaces

| `scope` | In scope |
| --- | --- |
| `allNamespaces` (the default) | every namespace but the system ones and those in `excludeNamespaces` |
| `labelledNamespaces` | only namespaces labelled `policy.sigstore.dev/include=true` |

The system namespaces, `kube-system`, `kube-public`, `kube-node-lease`, `vela-system` and `cosign-system`, are never
in scope under either, and a namespace labelled `policy.sigstore.dev/exclude` is skipped under both.

`allNamespaces` suits a cluster where the platform team writes the policies: a policy names the images it covers, so
being in scope costs a namespace nothing until a policy names its images. `labelledNamespaces` suits rolling the
check out one team at a time, at the price of someone labelling each Namespace by hand: a Namespace is cluster-wide,
so an Application outside `vela-system` can't label its own.

## Which images

With `noMatch=allow`, the default, an image no policy names is admitted unchecked, so policies opt images in by glob:

| `noMatch` | An image no policy names |
| --- | --- |
| `allow` | is admitted |
| `warn` | is admitted, with a warning to whoever applied it |
| `deny` | is refused, so every image in scope needs a policy |

`deny` is the strict end: write an `allow` policy for each image you trust unchecked, such as `registry.k8s.io/pause*`,
before turning it on.

## Which workloads

`appliesTo` narrows a policy further. `all`, the default, checks every pod in scope whose image the policy names.
`opted-in` checks only workloads labelled `sigstore.oam.dev/policy: <policy>`, which the `signed-images` trait, and the
`sigstore-require-signed-images` policy, add.

## Rolling a policy out

Write it with `mode: warn` first. policy-controller admits the pods it would have refused, with a warning naming the
image and what was missing, so `kubectl` and the Application's events show what would break:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: image-policies
  namespace: vela-system
spec:
  components:
    - name: platform-signed
      type: sigstore/v1alpha1/image-policy
      properties:
        images:
          - ghcr.io/acme/**
        verify:
          key:
            secretRef: acme-cosign-pub
        mode: warn
```

Once nothing warns, drop `mode`, and the policy enforces.
