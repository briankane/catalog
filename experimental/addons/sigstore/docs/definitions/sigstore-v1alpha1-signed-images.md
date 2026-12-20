The trait labels a workload and its pods `sigstore.oam.dev/policy: <policy>`, which an image policy with
`appliesTo: opted-in` checks. It applies to Deployments, StatefulSets, DaemonSets, Jobs and CronJobs. Changing it
restarts the pods.

Its status names the policy: a trait sees only what it renders, not the pods, so whether they passed shows in the
pods themselves. A pod the policy refuses never starts, and the workload's events say why.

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
      traits:
        - type: sigstore/v1alpha1/signed-images
          properties:
            policy: platform-signed
```
