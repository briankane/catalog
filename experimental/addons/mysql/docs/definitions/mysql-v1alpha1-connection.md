The source reads a MySQL cluster that another component, or another Application, runs, and gives how to reach it: the `host`, the
`port` for writes and `readPort` for reads, `secrets`, the name of each user's Secret by user name, the `caSecret` with its CA
certificate, its `version`, and whether it's `ready`. It reads no password: an app takes its own from its user's Secret, by
name.

With one instance, `readPort` is `3306` too, as there's no standby to read from.

Reading it from the cluster, rather than writing the host by hand, stops the Application before it deploys when the cluster
isn't there. A read is cached for a minute, and a failed read serves the last good one. Sources read the hub, so the cluster
must run there. Reading a source needs KubeVela's `featureGates.enableCelExpressions`, and the Application's
`app.oam.dev/cel-expressions` annotation.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: catalogue
  namespace: mysql
  annotations:
    app.oam.dev/cel-expressions: "true"
spec:
  sources:
    - name: db
      type: mysql/v1alpha1/connection
      properties:
        name: shop-db
  components:
    - name: catalogue
      type: webservice
      properties:
        image: ghcr.io/acme/catalogue:1.0.0
        env:
          - name: DB_HOST
            value: "$(source.db.host)"
          - name: DB_READ_PORT
            value: "$(source.db.readPort)"
          - name: DB_USER
            value: shop
          - name: DB_PASSWORD
            valueFrom:
              secretKeyRef:
                name: "$(source.db.secrets.shop)"
                key: password
```
