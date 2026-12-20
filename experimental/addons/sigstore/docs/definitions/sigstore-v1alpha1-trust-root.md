The component writes a TrustRoot: Sigstore trust material an image policy can name in place of Sigstore's public
instance, for an air-gapped cluster or a private Sigstore. Everything in it is public. A TrustRoot is cluster-wide, so
the component is for Applications in `vela-system`.

`source` takes one of three:

| `source` | Trusts |
| --- | --- |
| `mirror` | a TUF repository the controller reads and keeps current, from its `url` and initial `root` |
| `repository` | a TUF repository copied in as a base64 gzipped tarball, 512 KiB at most, which nothing refreshes |
| `keys` | a private Sigstore's certificate authorities, transparency logs, CT logs and timestamp authorities |

A root given as JSON is stored as base64, as the TrustRoot takes it. The status says whether policy-controller loaded
it.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: trust-roots
  namespace: vela-system
spec:
  components:
    - name: sigstore-mirror
      type: sigstore/v1alpha1/trust-root
      properties:
        source:
          mirror:
            url: https://tuf.internal.example.com
            root: '{"signed": {"_type": "root"}}'
```
