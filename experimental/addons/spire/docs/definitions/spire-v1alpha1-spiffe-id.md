The component makes a ClusterSPIFFEID that SPIRE's controller-manager turns into registration entries: every pod in
`namespaces` that carries the `identity` a `workload-api` trait names, or the `podLabels` given, gets
`spiffe://<trust domain>/<path>`. The trust domain is always the server's; `path` is a literal, with no templates and no
`..`.

`dnsNames` go into the X.509-SVID as DNS names, for clients that check host names. `federatesWith` gives the pods the
bundles of other trust domains, each joined by a `federation` component, so they can verify those domains' workloads.

A ClusterSPIFFEID is cluster-wide and can give any pod any identity, so the component is refused outside `vela-system`.
One with neither `identity` nor `podLabels` would name every pod in its namespaces, and is refused too.

The component is healthy once every selected pod has its entry. Its message counts the pods and entries, and names
failures with the command that shows why.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: identities
  namespace: vela-system
spec:
  components:
    - name: payments-api
      type: spire/v1alpha1/spiffe-id
      properties:
        path: /payments/api
        namespaces: [payments]
        identity: payments-api
        dnsNames: [api.payments.svc]
```
