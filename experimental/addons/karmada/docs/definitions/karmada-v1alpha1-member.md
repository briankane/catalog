---
title: member
---

## Narrow the agent

`karmada-agent` is cluster-admin on its member by default. To let it apply only some kinds, list them:

```yaml
      type: karmada/v1alpha1/member
      properties:
        name: eu-west
        allowedKinds:
          - apiGroups: [apps]
            resources: [deployments]
          - apiGroups: [""]
            resources: [services, configmaps]
```

The agent keeps what it needs to run whatever is listed: namespaces, its lease, events, and reading nodes, pods and
CRDs. A Work for anything else fails on this member.
