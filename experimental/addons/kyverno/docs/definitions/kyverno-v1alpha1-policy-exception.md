The trait makes a Kyverno PolicyException letting the component's own objects through the policies it names, with
the `reason` kept on it for whoever reviews it, and an optional `expiresAt` after which it stops counting. The
exception goes in before the component's own objects, so a policy already refusing them lets them through on the first
deploy.

Kyverno honours exceptions only where the kyverno addon was enabled with `policyExceptions=true`; it's off by
default, so a platform team decides whether app teams may opt out of its policies at all. `exceptionNamespace` then
limits the namespace exceptions count in. Whatever the namespace, each exception the trait makes reaches only objects
labelled with its own Application and component, in the Application's namespace, so it can't excuse anyone else's.

Name each policy by `kind` and `name`. The kind defaults to NamespacedValidatingPolicy, what the
[`validating-policy`](/addons/catalog/kyverno/definitions/kyverno-v1alpha1-validating-policy) component makes by
default; for a cluster-wide one, say `ValidatingPolicy`. Excepted objects show in the policy reports as skipped, or as
passing with `reportAs: pass`.

## Example

A log shipper that has to read `/var/log` from each node, let through the platform's `disallow-host-path`:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: logging
  namespace: logging
spec:
  components:
    - name: log-shipper
      type: daemon
      properties:
        image: timberio/vector:0.43.0-debian
      traits:
        - type: kyverno/v1alpha1/policy-exception
          properties:
            policies:
              - kind: ValidatingPolicy
                name: disallow-host-path
            reason: the log shipper reads /var/log from the node
```
