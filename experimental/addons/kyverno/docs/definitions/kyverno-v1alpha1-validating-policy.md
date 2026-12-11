The component makes a Kyverno ValidatingPolicy: one or more CEL expressions every object of the kinds it names must
make true when it is created or updated. `object` is the object being written and `oldObject` what it replaces. A
failing object is recorded in the policy reports with `action: Audit`, let through with a warning with `Warn`, or
refused with `Deny`, with the rule's message.

By default the policy is a NamespacedValidatingPolicy, covering the Application's namespace alone, which suits an
app team's own rules. `scope: cluster` makes a ValidatingPolicy covering every namespace Kyverno checks, narrowed by
`namespaceSelector` if you like; that's a platform team's tool, and needs the right to write cluster-scoped objects.

A rule on `pods` covers the Deployments, StatefulSets, DaemonSets, Jobs and CronJobs that make them too: Kyverno
writes the matching rules for each, so a bad Deployment is refused when it is applied, not when its pods fail to
start later.

The component is healthy once Kyverno has its webhook up for the policy. A policy that doesn't compile shows
Kyverno's own message in the status. One on a kind Kyverno's reports controller can't read, such as KubeVela's own,
still admits and refuses as written but reports "not ready for reporting", naming the missing access.

## Example

Pods may not mount a node's paths, in any namespace labelled `tier: apps`, audited:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: platform-policies
  namespace: default
spec:
  components:
    - name: disallow-host-path
      type: kyverno/v1alpha1/validating-policy
      properties:
        scope: cluster
        resources:
          - resource: pods
        rules:
          - expression: "!has(object.spec.volumes) || object.spec.volumes.all(v, !has(v.hostPath))"
            message: hostPath volumes are not allowed
        namespaceSelector:
          matchLabels:
            tier: apps
```

Switch `action` to `Deny` once the reports show nothing you'd want to keep running.
