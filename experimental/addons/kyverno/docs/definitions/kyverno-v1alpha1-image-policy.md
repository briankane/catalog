The component makes a Kyverno ImageValidatingPolicy: a Pod may run an image matching one of the `images` patterns
only if it is signed, by whoever `verify` names. Images matching no pattern are left alone.

`verify` is one of:

- `keyless`: signed with cosign through Sigstore, by an OIDC identity: the `issuer`, and either the exact `subject` or
  a `subjectRegExp`. For a GitHub Actions workflow, the issuer is `https://token.actions.githubusercontent.com` and
  the subject the workflow's URL at its ref. Checked against the public Rekor unless `rekorURL` names another.
- `key`: signed with cosign by a key pair, given as its PEM `publicKey` or as a `kms` URI Kyverno can read.

Once an image is verified, Kyverno rewrites it in the Pod to the digest it checked, so a tag moved afterwards can't
swap the image (`mutateDigest`). Private registries need `registrySecrets`: Secrets in Kyverno's namespace, of type
`kubernetes.io/dockerconfigjson`. Kyverno doesn't use a Pod's own pull secrets.

The policy covers Pods, and through Kyverno the Deployments, StatefulSets, DaemonSets, Jobs and CronJobs that make
them. Every Pod it covers is checked against the registry when it is written, so with `failurePolicy: Fail`, the
default, a registry Kyverno can't reach refuses new Pods: set it to `Ignore` if that's worse than an unchecked image.

## Example

Images from `ghcr.io/acme` in `shop` must be signed by the shop's release workflow:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-images
  namespace: shop
spec:
  components:
    - name: signed-images
      type: kyverno/v1alpha1/image-policy
      properties:
        images:
          - ghcr.io/acme/*
        verify:
          keyless:
            issuer: https://token.actions.githubusercontent.com
            subject: https://github.com/acme/shop/.github/workflows/release.yaml@refs/heads/main
        action: Deny
```
