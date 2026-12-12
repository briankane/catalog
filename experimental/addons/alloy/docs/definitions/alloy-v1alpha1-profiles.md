The trait has the Alloy on each pod's node pull the component's pprof profiles into Pyroscope, when the addon runs
`profiles`. It annotates the pod template with `profiles.grafana.com/<type>.scrape` and `.port` for each of `types`
(`cpu` and `memory` by default; also `goroutine`, `block`, `mutex`, and `fgprof` for an app serving `/debug/fgprof`),
read from the pprof endpoints a Go app serves under `/debug/pprof` on `port`. Block and mutex profiles are empty unless
the app turns their sampling on.

It changes the pod template, so the pods roll. The trait writes nothing of its own, so its status says what is pulled,
not that it arrives: the profiles show in Pyroscope under `service_name` of the namespace and component, such as
`team-web/checkout`.

## Example

A Go service serving pprof on 6060:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: checkout
  namespace: team-web
spec:
  components:
    - name: checkout
      type: webservice
      properties:
        image: registry.example.com/checkout:1.4.0
        ports:
          - port: 6060
      traits:
        - type: alloy/v1alpha1/profiles
          properties:
            port: 6060
            types: [cpu, memory, goroutine]
```
