---
title: propagation
---

## Duplicated or divided

`replicas.mode: duplicated`, the default, gives each member the full replica count. `divided` splits it: by what each
member has room for, or by the `weights` given.

```yaml
        - type: karmada/v1alpha1/propagation
          properties:
            clusters: [eu-west, us-east]
            replicas:
              mode: divided
              weights:
                - {cluster: eu-west, weight: 2}
                - {cluster: us-east, weight: 1}
```

An Application placed through Karmada is always duplicated.

## Spread

`spread` keeps placement across groups: `{by: cluster, min: 2}` places onto at least two members. A spread by region,
zone or provider needs a spread by cluster beside it, as Karmada requires.

## What goes with it

The trait places the component's workload and every other object the component renders, and, with
`propagateDeps` (on by default), the ConfigMaps, Secrets and ServiceAccounts the workload refers to.
