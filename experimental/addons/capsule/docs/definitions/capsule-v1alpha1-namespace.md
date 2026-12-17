The component makes a namespace in a Capsule tenant, named after the component, with the tenant's
`capsule.clastix.io/tenant` label. Capsule only lets a tenant's owners create its namespaces, so the namespace is
created as whoever KubeVela writes as:

- With KubeVela applying as the Application's author (`--authentication-with-user`), it's the author, and the
  namespace lands in their tenant. They need the group pattern and the right to read namespaces set up first: see
  [KubeVela and Capsule](/addons/catalog/capsule/guide#kubevela-and-capsule).
- With KubeVela applying as itself, Capsule refuses it, since KubeVela's ServiceAccount owns no tenant. The tenant's
  owners create its namespaces themselves.

Capsule adds an owner reference to the tenant; KubeVela keeps it, and the label, when the component is applied
again. The component is healthy once Capsule has put the namespace in the tenant, and says "In tenant payments".

Deleting the namespace deletes everything in it, so keep it in an Application of its own, apart from the
Applications deploying into it.

## Example

alice's development namespace in `payments`, written by alice:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: payments-namespaces
  namespace: payments-apps
spec:
  components:
    - name: payments-dev
      type: capsule/v1alpha1/namespace
      properties:
        tenant: payments
        labels:
          stage: dev
```
