# sigstore

Installs Sigstore's [policy-controller](https://github.com/sigstore/policy-controller) from the `policy-controller`
chart `0.10.8`, running controller `v0.15.1`, so pods start only from images signed the way an image policy says. The
addon's `sigstore/v1alpha1` definitions write the policies: `image-policy` says which images need which signatures,
`trust-root` trusts a private or mirrored Sigstore, `signed-images` opts a workload into a policy, and `verify` checks
images in a workflow step before anything deploys.

It needs KubeVela 1.12 or later and Kubernetes 1.33 or later.

## Install

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable sigstore
```

Every namespace but the system ones is in scope, and an image no policy names is admitted unchecked, so nothing changes
until you write a policy. The webhook fails closed: pods in scope can't start while no webhook pod runs, which is why it
runs two replicas with a PodDisruptionBudget.

## Disable

```shell
vela addon disable sigstore
```

Refused while any image policy or trust root exists. The webhooks go before the controller, so pods never meet a
webhook with nothing behind it, and the CRDs go last. See the [guide](https://kubevela.io/addons/catalog/sigstore/guide)
for the details.
