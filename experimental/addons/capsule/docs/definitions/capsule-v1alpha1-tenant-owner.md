The component makes a Capsule TenantOwner: a user, group or ServiceAccount that every tenant whose `ownerLabels` all
match its labels takes as an owner. It suits an owner shared between tenants, such as an on-call group, written once
rather than in each tenant's `owners`.

`aggregate` is on by default, which makes the owner a Capsule user too, without listing it in the addon's `users`.
`clusterRoles` are what the owner gets in each of its tenants' namespaces, Capsule's `admin` and
`capsule-namespace-deleter` by default.

The component is healthy once Capsule has reconciled it, and names the tenants it owns, or says no tenant selects it
yet.

## Example

The platform on-call group, owning every tenant labelled `team: payments` in its `ownerLabels`:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: tenant-owners
  namespace: platform
spec:
  components:
    - name: payments-oncall
      type: capsule/v1alpha1/tenant-owner
      properties:
        kind: Group
        name: payments-oncall
        labels:
          team: payments
```
