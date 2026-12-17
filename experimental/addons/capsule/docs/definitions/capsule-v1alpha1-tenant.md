The component makes a Capsule Tenant. Its owners create the tenant's namespaces themselves, with
`kubectl create namespace` or the `capsule/v1alpha1/namespace` component, and get admin in each one. Capsule holds the
tenant to what the component sets: how many namespaces it may have, quotas over all of them together, the storage,
priority, runtime, ingress and gateway classes its objects may use, the registries its images may come from, and the
node labels its pods are scheduled by.

An owner must also be a Capsule user, as the addon's `users` lists them: by default, anyone in the group
`projectcapsule.dev`. Owners can come from `owners`, and from the `capsule/v1alpha1/tenant-owner` components whose
labels match all of `ownerLabels`.

Registries are prefixes of the image as written, so `ghcr.io/acme` allows `ghcr.io/acme/shop:1.0` and refuses
everything else. `nginx:1.27` names no registry and matches none: allow `docker.io/library` and write the image in
full.

`preventDeletion` is on by default, since deleting a Tenant deletes every namespace in it and everything they hold.
While it's on, removing the component or deleting its Application leaves the Tenant in place, and KubeVela keeps
retrying with Capsule's refusal on the Application. Set it `false` and apply before removing the component to really
delete the tenant.

The component is healthy once Capsule has the tenant ready. Its message counts the namespaces, against
`namespaceQuota` where there is one, such as "Ready, 1 of 3 namespaces", and says when the tenant is cordoned.

`rules` passes more of Capsule's own rules straight to the Tenant, after those the fields make. Capsule marks that
API as not final, so they may need changing on a Capsule upgrade.

## Example

A tenant for the payments team, owned by alice and by every TenantOwner labelled `team: payments`, with at most three
namespaces, a quota over all of them together, one storage class, and images from two registries:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: tenants
  namespace: platform
spec:
  components:
    - name: payments
      type: capsule/v1alpha1/tenant
      properties:
        owners:
          - kind: User
            name: alice
        ownerLabels:
          team: payments
        namespaceQuota: 3
        quotas:
          - name: compute
            hard:
              requests.cpu: "8"
              requests.memory: 16Gi
        storageClasses:
          allowed: [standard]
          default: standard
        registries: [docker.io/library, ghcr.io/acme]
        additionalRoleBindings:
          - clusterRole: view
            subjects:
              - kind: Group
                name: auditors
```
