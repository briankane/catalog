The component writes a ClusterImagePolicy: which images, by glob, need which signatures before policy-controller
admits a pod running them. A ClusterImagePolicy applies to every namespace in scope, so the component is for
Applications in `vela-system`.

`verify` takes one of four:

| `verify` | Admits an image |
| --- | --- |
| `keyless` | signed with a Fulcio certificate issued to the identity given, and logged in Rekor. `issuer` or `issuerRegExp`, and `subject` or `subjectRegExp`, one of each |
| `key` | signed by the key given: `publicKey` inline (PEM), `secretRef` (a Secret in `cosign-system` holding it, under `cosign.pub`), or `kms` (a KMS URI the webhook's identity may read) |
| `allow` | always, unchecked |
| `deny` | never, with `message` if given |

`images` are globs over image references. policy-controller matches them as it normalises a reference, where Docker
Hub is `index.docker.io` and its official images are under `library/`, so the component writes `docker.io/oamdev/*`,
`oamdev/*` and `nginx*` as `index.docker.io/oamdev/*` and `index.docker.io/library/nginx*`.

A private key is refused, without being repeated in the error. `format: bundle` reads cosign v3's bundle signatures;
`legacy`, the default, reads cosign's earlier ones. `attestations` asks for signed attestations too, by predicate
type, each optionally checked by a CUE or Rego policy. `mode: warn` admits what it would refuse, with a warning.
`appliesTo: opted-in` checks only workloads the `signed-images` trait labels for it.

The status says what the policy enforces, or why policy-controller didn't accept it.

## Example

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
