---
title: override
---

## A mirror on one member

```yaml
        - type: karmada/v1alpha1/override
          properties:
            rules:
              - name: west-mirror
                clusters: [eu-west]
                image:
                  registry: mirror.eu-west.example
```

Each rule changes the workload alone, on the members it names: its image's registry or tag, a container's arguments,
labels, annotations or the replica count. A rule that changes nothing is refused.
