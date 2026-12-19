The trait mounts SPIRE's Workload API into the workload's pods, through the `csi.spiffe.io` driver the addon installs,
and sets `SPIFFE_ENDPOINT_SOCKET` in each container to the agent's socket. The SPIFFE libraries, spiffe-helper and Envoy
read that variable to fetch the pod's identity, and get a new one before the old expires.

It labels the pods `spire.oam.dev/workload-api: "true"`, which gives them the default identity,
`spiffe://<trust domain>/ns/<namespace>/sa/<service account>`, and with `identity`, labels them for a `spiffe-id`
component to name. It applies to Deployments, StatefulSets, DaemonSets, Jobs and CronJobs.

`containers` limits the mount to the containers named, such as a proxy sidecar; a name the workload doesn't have is
refused. The volume is read-only. Changing the trait restarts the pods.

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
        - type: spire/v1alpha1/workload-api
          properties:
            identity: payments-api
```
