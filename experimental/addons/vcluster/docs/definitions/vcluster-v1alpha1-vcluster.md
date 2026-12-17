---
title: vcluster
---

## Examples

A virtual cluster for a team, fenced in by a quota, and picked by its labels:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: vcluster-payments
  namespace: vela-system
spec:
  components:
    - name: payments
      type: vcluster/v1alpha1/vcluster
      properties:
        kubernetesVersion: v1.35.12
        isolation: true
        quota: {cpu: "8", memory: 16Gi, pods: 50}
        namespaces: [payments]
        cluster:
          labels: {team: payments, env: dev}
          alias: Payments (dev)
```

A virtual cluster on the managed cluster `eu-1`, exposed through a load balancer so the hub can register it:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: vcluster-eu
  namespace: vela-system
spec:
  components:
    - name: eu-dev
      type: vcluster/v1alpha1/vcluster
      properties:
        namespaces: [shop]
        expose: {type: LoadBalancer}
        cluster:
          labels: {region: eu}
  policies:
    - name: eu
      type: topology
      properties: {clusters: [eu-1]}
```

A virtual cluster from outside `vela-system`, not registered, for people to reach with `vcluster connect`:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: sandbox
  namespace: team-a
spec:
  components:
    - name: sandbox
      type: vcluster/v1alpha1/vcluster
      properties:
        register: false
        persistence: {size: 10Gi}
```

For a preview environment per pull request, see [Preview environments](/addons/catalog/vcluster/previews).
