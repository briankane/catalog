Lets an agent or sandbox reach the origins named, and nothing else. On Agent Substrate a sandbox's traffic leaves
through its egress gateway, which refuses any origin no policy grants. The trait renders an EgressPolicy,
`<component>-egress`, and points the Agent or SandboxTemplate at it.

An origin can carry a credential: the gateway reads it from a Secret and adds it as a header to each request on the
way out, so the key never enters the sandbox, and never the Application either, which holds only the Secret's name.
The Secret sits in the component's namespace, and the gateway can read it only where the agent-substrate addon's
`credentialAccess` lets the atespace kagent made for that namespace read its Secrets. Instead of a Secret, an origin can
take an `actorJwt`: a short-lived token naming the agent, for a service that trusts Agent Substrate's issuer.

Whether kagent admitted the policy shows on the component, as its `EgressPoliciesApplied` condition. One trait holds
every destination: a component naming another EgressPolicy already is refused.

## Example

An agent that drafts release notes reaches GitHub's API with a token, and the raw content host without one:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: release-notes
  namespace: team-a
spec:
  components:
    - name: writer
      type: kagent/v2alpha1/agent
      properties:
        harness: runtime
        template:
          inline:
            model:
              name: haiku
            systemPrompt: |
              You draft release notes from the merged pull requests of team-a's repositories.
      traits:
        - type: kagent/v2alpha1/egress
          properties:
            destinations:
              - origin: https://api.github.com
                credential:
                  header: Authorization
                  prefix: "Bearer "
                  secret:
                    name: github
                    key: token
              - origin: https://*.githubusercontent.com
```
