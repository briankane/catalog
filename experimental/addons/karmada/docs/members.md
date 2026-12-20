---
title: Members
---

## How a member joins

| Step | Where | What |
| --- | --- | --- |
| 1 | Hub | A `member-grant` component names the member and the namespaces that may place onto it. |
| 2 | Hub | The registrar issues a one-hour join token into `karmada-system/karmada-join-<member>`. |
| 3 | You | Copy that Secret to the member as `karmada-system/karmada-join`. |
| 4 | Member | A `member` component runs `karmada-agent`. Its register step asks for a certificate with the token. |
| 5 | Hub | The registrar checks the request against the grant and approves it. |
| 6 | Member | The agent registers its Cluster and pulls its work; the registrar then deletes the token. |

The grant's status says where it is: `WaitingForMember` while the token waits, `Joined` once the agent has its
certificate, with the date the certificate runs to.

```shell
vela status karmada-members -n vela-system
```

## Renewal

The agent renews its own certificate when a fifth of its lifetime is left, through the same approval, and restarts on
the new one. Nothing needs copying. An agent that's been down longer than its certificate lasts needs a new token: the
registrar issues one into `karmada-join-<member>` on the hub when it sees no live certificate, and the member's status
says to copy it.

An agent renews for as long as its current certificate lasts. After lowering `agentCertificateTTL`, the registrar
refuses each agent's next renewal as too long, and the agent carries on until its certificate runs out; the registrar
then issues a new token, which joins it on the new lifetime. Copy the token in, as for a first join.

## Removing a member

Delete the member's `member-grant` component. The registrar removes its Cluster from the control plane, its RBAC and
any token, and Karmada moves the member's work elsewhere if its policies allow. Then delete the `member` component on the
member to stop the agent.

## Labels and taints

A grant's `labels` and `taints` go on the member's Cluster in Karmada, where `propagation` traits select on them.
Karmada's own keys (`cluster.karmada.io/`) are refused; Karmada sets its own taints, such as `not-ready`, itself.
