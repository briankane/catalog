The component makes a ClusterFederatedTrustDomain: the SPIRE server fetches the other trust domain's bundle from
`bundleEndpointURL` and keeps it current. Workloads get it when their `spiffe-id` lists the trust domain in
`federatesWith`.

`profile` says how the server checks the endpoint. `httpsSpiffe`, SPIRE's own bundle endpoint, proves its SPIFFE ID in
the other trust domain, so `endpointSPIFFEID` must be in it and the first fetch needs `bundle`, the other side's bundle
as `spire-server bundle show -format spiffe` prints it. `httpsWeb` is for an endpoint behind a web certificate the
server trusts. The URL must be https.

A trust domain trusted here is trusted cluster-wide, so the component is refused outside `vela-system`. A
ClusterFederatedTrustDomain has no status, so the component's message says what the server was told.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: federation
  namespace: vela-system
spec:
  components:
    - name: us
      type: spire/v1alpha1/federation
      properties:
        trustDomain: us.example.com
        bundleEndpointURL: https://spire-bundle.us.example.com:8443
        profile:
          httpsSpiffe:
            endpointSPIFFEID: spiffe://us.example.com/spire/server
```
