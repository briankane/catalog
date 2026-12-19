The component writes a SecurityException in the Application's namespace, which Kubescape reads at its next scan: the
posture controls and vulnerabilities it names are left out of that Application's results, or kept and marked as
accepted with `action: alert_only`. It applies to the Application's own workloads only, all of them or the
`components` named, and `images` narrows it further, by repository.

Each vulnerability is a VEX statement, as Kubescape takes them: `not_affected` needs a `justification`, `affected` an
`actionStatement`, and the component refuses either without. An exception accepting nothing is refused too.

`expiresAt` ends it: after that time the findings come back in the next scan, with nothing to delete. The author is the
Application, as `<namespace>/<name>`.

The component is healthy once the SecurityException is written; its message says what it accepts and until when. The
addon's `exceptions` parameter must be on, as it is by default, or the exception is kept and ignored.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: web
      type: webservice
      properties:
        image: nginx:1.27.3
    - name: web-accepted
      type: kubescape/v1alpha1/exception
      properties:
        reason: Not reachable from the web tier, and patched in the next base image
        expiresAt: "2027-03-31T00:00:00Z"
        components: [web]
        vulnerabilities:
          - id: CVE-2024-6387
            status: not_affected
            justification: vulnerable_code_not_in_execute_path
          - id: CVE-2023-44487
            status: affected
            actionStatement: Upgrade to nginx 1.27.4 in the next release
```
