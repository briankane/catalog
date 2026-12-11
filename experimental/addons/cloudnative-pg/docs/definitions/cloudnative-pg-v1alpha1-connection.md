The source reads a Postgres cluster that another component, or another Application, runs, and gives how to reach it:
`host` (the primary), `readHost` (the replicas), `port`, the app `database` and `owner`, the `secret` holding the
owner's credentials, the major `version`, whether it's `ready`, and the current `primary`. It reads no password: an
app takes that from the Secret, by name.

Reading it from the cluster, rather than writing the host by hand, stops the Application before it deploys when the
cluster isn't there, or is in another namespace than `namespace` says. A read is cached for a minute, and a failed
read serves the last good one. Sources read the hub unless `cluster` names another Kubernetes cluster; the hosts it
gives resolve on the cluster the Postgres runs on. Reading a source needs the Application's
`app.oam.dev/cel-expressions` annotation.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: reports
  namespace: default
  annotations: {app.oam.dev/cel-expressions: "true"}
spec:
  sources:
    - name: db
      type: cloudnative-pg/v1alpha1/connection
      properties:
        name: orders-db
  components:
    - name: reports
      type: webservice
      properties:
        image: ghcr.io/example/reports:1.0.0
        env:
          - name: PGHOST
            value: '$(source.db.readHost)'
          - name: PGDATABASE
            value: '$(source.db.database)'
          - name: PGPASSWORD
            valueFrom:
              secretKeyRef:
                name: '$(source.db.secret)'
                key: password
```
