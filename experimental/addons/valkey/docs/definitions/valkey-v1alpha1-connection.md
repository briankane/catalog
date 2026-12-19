The source reads a Valkey that another component, or another Application, runs, and gives how to reach it: the
`host` and `port` of its Service, whether it's `standalone` or a sharded `cluster`, the name of the `secret` holding
its password (empty for one that takes none), whether it serves `tls`, and whether it's `ready`. It reads no
password: an app takes its own from a Secret, by name.

Reading it from the cluster, rather than writing the host by hand, stops the Application before it deploys when the
Valkey isn't there, or is in another namespace than `namespace` says. A read is cached for a minute, and a failed
read serves the last good one. Sources read the hub, so the Valkey must run there. Reading a source needs the
Application's `app.oam.dev/cel-expressions` annotation.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
  annotations:
    app.oam.dev/cel-expressions: "true"
spec:
  sources:
    - name: cache
      type: valkey/v1alpha1/connection
      properties:
        name: sessions
        namespace: valkey
  components:
    - name: shop
      type: webservice
      properties:
        image: ghcr.io/example/shop:1.0.0
        env:
          - name: VALKEY_HOST
            value: '$(source.cache.host)'
          - name: VALKEY_MODE
            value: '$(source.cache.mode)'
          - name: VALKEY_PASSWORD
            valueFrom:
              secretKeyRef:
                name: sessions-password
                key: password
```
