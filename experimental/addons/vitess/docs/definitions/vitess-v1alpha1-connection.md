The source reads a Vitess cluster that another component, or another Application, runs, and gives how to reach it:
the `host` and `port` of its vtgate Service, its `keyspaces`, the name of the `usersSecret` vtgate reads, whether it
serves `tls` and from which `tlsSecret`, the Vitess major `version`, and whether it's `ready`. It reads no password: an
app takes its own from a Secret of its own, by name.

Reading it from the cluster, rather than writing the host by hand, stops the Application before it deploys when the
cluster isn't there, or is in another namespace than `namespace` says. A read is cached for a minute, and a failed
read serves the last good one. Sources read the hub, so the Vitess cluster must run there. Reading a source needs the
Application's `app.oam.dev/cel-expressions` annotation.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: vitess
  annotations: {app.oam.dev/cel-expressions: "true"}
spec:
  sources:
    - name: db
      type: vitess/v1alpha1/connection
      properties:
        name: orders
  components:
    - name: shop
      type: webservice
      properties:
        image: ghcr.io/example/shop:1.0.0
        env:
          - name: MYSQL_HOST
            value: '$(source.db.host)'
          - name: MYSQL_DATABASE
            value: commerce
          - name: MYSQL_PASSWORD
            valueFrom:
              secretKeyRef:
                name: shop-mysql
                key: password
