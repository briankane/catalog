---
title: Security
---

A Karmada control plane can write to every member it places work on, so the addon holds it to a few rules that
upstream leaves open. They're enforced inside the control plane by admission policies the registrar applies, and
refusals name the rule.

## Members join in pull mode only

In push mode the control plane holds a kubeconfig for each member and writes to it directly, so whoever controls the
control plane controls every member. Here the agent on each member pulls its own work, with the member's own
credentials, and the hub holds nothing of the member's.

Push mode needs the member's credentials in a Secret in `karmada-cluster`, and the control plane refuses every Secret
there. The agent runs with `--report-secrets=None`, so it reports none either. Karmada serves Clusters from its own
API server, which runs no admission policies, so the registrar holds them to it instead, within its next pass,
every 15 seconds or so, and logs why: it removes a Cluster no grant names, and puts a granted member's Cluster back in
pull mode, dropping any Secret it names.

An agent's RBAC lets it change and delete only its own Cluster: `system:karmada:agent:eu-west` can't touch `us-east`.
A Cluster it makes under another name has no grant, so the registrar removes it.

## Joining

Karmada's own approver signs any certificate request from a bootstrap token. The addon turns it off, and the
registrar approves a request only when:

- it comes from a join token the registrar issued, for the member that token was issued for;
- the member has a grant;
- it asks for the agent's identity (`system:karmada:agent:<member>`, group `system:karmadas`) and nothing more: client
  auth only, no other names, no longer than the agent certificate's lifetime.

It denies anything else that asks for an agent identity, with the reason, and leaves requests that have nothing to do
with agents alone. A join token can't create a request under any other name, so it can't be used to ask for an admin
certificate.

Join tokens last an hour and are used once: a request's name carries its token's id, so a token can ask only once,
and the registrar deletes the token and clears the join Secret on the hub as soon as the agent has registered. Agent certificates last 24 hours by default (`agentCertificateTTL`), and the agent
renews its own before a fifth is left; the control plane's signer refuses to issue anything longer.

## Placement

A namespace places only onto the members whose grants name it. The registrar writes the list into each granted
namespace in the control plane, and the control plane refuses a PropagationPolicy that names another member, by name,
in an affinity group or in a static weight, and a scheduling result that puts work on one. A namespace no grant names
can't place anywhere.

Grants and members are for the platform: the `member-grant` and `member` components run only from Applications in
`vela-system`.

## What KubeVela keeps

KubeVela records each object an Application applies in its ResourceTracker. The addon renders no credential: the
Secrets it makes (the join Secret, the agent's kubeconfig, KubeVela's cluster Secret) are rendered as names only, and
the registrar or the agent writes their contents. KubeVela's token for the control plane lasts an hour
(`kubevelaTokenTTL`) and the registrar mints the next before it runs out.

## The member's agent

By default the agent is cluster-admin on its member, as upstream's is, since it applies whatever the control plane
places there. Narrow it with the `member` component's `allowedKinds`: work for anything left out fails on that member,
and Karmada reports the failure.
