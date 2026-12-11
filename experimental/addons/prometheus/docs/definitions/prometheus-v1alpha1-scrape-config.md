The component makes a ScrapeConfig that has Prometheus scrape targets outside the cluster by address: a database
host's exporter, an appliance, a VM. Every target in it shares the path, scheme, interval and credentials, and
`targetLabels` are added to every series from them; targets that differ get a component each.

A password or a token is read from a Secret in the Application's namespace, which `basicAuth` or `bearerToken` names,
never from the Application. The status names each Prometheus that took the config.

## Example

Two Postgres exporters on hosts outside the cluster, behind basic auth. The `pg-exporter` Secret holds `username` and
`password`:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: databases
  namespace: default
spec:
  components:
    - name: postgres
      type: prometheus/v1alpha1/scrape-config
      properties:
        targets:
          - db-1.example.com:9187
          - db-2.example.com:9187
        targetLabels:
          env: prod
        basicAuth:
          secret: pg-exporter
```
