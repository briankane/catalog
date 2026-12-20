The workflow step checks images against an image policy before anything deploys, with policy-controller's own
tester, in a Job in the Application's namespace. The step fails when an image lacks a signature or attestation the
policy asks for, naming the Job whose log says why.

The Job downloads the tester from policy-controller's `v0.15.1` release, or the mirror `testerURL` names, and checks
it against the release's checksum before running it. The policy must name each image, as the tester refuses one it
doesn't. Keyless and inline-key policies are checked; a key in a Secret or a KMS is the webhook's alone. `timeout`,
ten minutes by default, covers the download too.

## Example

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
