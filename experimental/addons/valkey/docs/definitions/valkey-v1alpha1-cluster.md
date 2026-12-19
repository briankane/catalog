The component runs a Valkey through valkey-operator: one standalone server by default, or a sharded Valkey Cluster
with `mode: cluster`, behind a Service named for the component on port 6379. It's a cache unless `persistence` says
otherwise: no volumes, and a restarted node comes back empty.

Its password is one the operator generates into a Secret named for the component, key `password`, or one from a
Secret `auth` names. The component never holds a password. A Valkey with none at all needs `allowAnonymous`.
`isolation`, on by default, lets in only the Application's own namespace, the namespaces in `shareWith` and the
operator.

With `persistence` on, `keepVolumes` must be chosen, and a cluster's takeover of a primary that came back empty waits
for someone's approval: see [Failover](/addons/catalog/valkey/failover).

The status is healthy once the Valkey is `Ready` on its current spec. Its details give the `host`, `port`, `mode`,
the name of the password's `secret` and whether it serves `tls`.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: sessions
  namespace: valkey
spec:
  components:
    - name: sessions
      type: valkey/v1alpha1/cluster
      properties:
        mode: cluster
        shards: 3
        replicas: 1
        persistence: aof
        keepVolumes: true
        storage:
          size: 5Gi
        auth:
          secret: sessions-password
        shareWith:
          - shop
```
