The component makes a Gatekeeper constraint of any kind a ConstraintTemplate makes: where the template's policy
holds, what Gatekeeper does about an object that breaks it, and the template's parameters as its schema takes them.
Use it for templates of your own, from `gatekeeper/v1alpha1/policy`. Every template in the gatekeeper-library has a
component of its own, such as `gatekeeper/v1alpha1/labels` for `K8sRequiredLabels`, which takes the template's
parameters as a form; this one takes them as written.

Constraints are cluster scoped: the constraint is named the component, whichever Application it's in, and applies in
every namespace Gatekeeper checks unless `match` narrows it. So prefix the name with something of your own, and keep
the component out of reach of app teams. `match.kinds` needs at least one kind: a constraint over every kind would
check KubeVela's and the addons' own cluster-scoped objects too.

`enforcementAction: deny` refuses a write that breaks it, `warn` lets it through with a warning, and `dryrun` lets it
through. Gatekeeper's audit reports what in the cluster breaks it whichever is set, every 60 seconds by default.

The component is healthy once every Gatekeeper pod enforces it, and says what the last audit found: the count, and
the first object it names. Violations never make it unhealthy; the constraint is doing its job. A constraint whose
parameters don't fit its template shows Gatekeeper's error. Its template has to be there first: in the same
Application, make the constraint depend on the `gatekeeper/v1alpha1/policy` component.

## Example

Report every namespace without an `owner` label, refusing nothing, with the library's `k8srequiredlabels` template
installed by the addon:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: namespace-owners
  namespace: platform
spec:
  components:
    - name: platform-namespace-owner
      type: gatekeeper/v1alpha1/constraint
      properties:
        kind: K8sRequiredLabels
        enforcementAction: dryrun
        match:
          kinds:
            - kinds:
                - Namespace
        parameters:
          labels:
            - key: owner
```
