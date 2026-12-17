---
title: Capsule
---

The capsule addon installs [Capsule](https://projectcapsule.dev), the multi-tenancy operator, from its own
[chart](https://github.com/projectcapsule/capsule/tree/main/charts/capsule). Capsule groups namespaces into tenants. A
tenant's owners create namespaces themselves, with plain `kubectl create namespace`, and Capsule puts each one in their
tenant, gives them admin in it, and holds the tenant to its rules: how many namespaces it may have, quotas over all of
them together, which storage, priority, runtime, ingress and gateway classes it may use, and which registries its
images may come from.

The addon's definitions are the `v1alpha1` API line of the `capsule` crate, so an Application names each one in full,
as `capsule/v1alpha1/tenant`; the installed definition is `capsule-v1alpha1-tenant`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each
has its own reference page, linked from the [addon's overview](/addons/catalog/capsule/).

| Definition | What it makes |
| --- | --- |
| `capsule/v1alpha1/tenant` | A Tenant: its owners, namespace count, quotas, classes, registries and node selector |
| `capsule/v1alpha1/namespace` | A namespace in a tenant, created as the Application's author |
| `capsule/v1alpha1/tenant-owner` | A TenantOwner: a user, group or ServiceAccount that tenants take as an owner by its labels |

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable capsule
```

This installs the capsule chart `0.16.0`, which is Capsule `0.16.0`, from `https://projectcapsule.github.io/charts`
into `capsule-system`, on every cluster, or the ones `clusters` names. Tenants are per cluster, so a tenant written
for a cluster the addon isn't on goes nowhere. Check it is running:

```shell
vela status addon-capsule -n vela-system
```

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `version` takes a chart version from `0.16.0`, the
first whose Tenant takes quotas and registries as the definitions write them, exact or a range within one minor such
as `~0.16.0`. Going back to an older chart is refused, as is skipping a minor, since Capsule's CRDs change between
them.

### CRDs

Helm creates Capsule's 14 CRDs from the chart on the first install. The chart also runs a Job ahead of every install
and upgrade that applies them again, server-side, so they move with the chart, which Helm never does for CRDs alone.
Disabling the addon leaves them, with every tenant in them.

### Certificates

Capsule's webhooks need a TLS certificate. By default Capsule makes its own and keeps it current, and needs nothing
else. `certificates=cert-manager` has cert-manager issue it instead, and needs the cert-manager addon 3.0.0 or later,
which the addon enables when it is missing:

```shell
vela addon enable capsule certificates=cert-manager
```

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later;
`installWith=argo` writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the
experimental registry, and the addon enables either dependency when it is missing; an older one already enabled is
refused. The addon waits until Flux or Argo CD has the chart running before it reports healthy.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/capsule/parameters) page. A parameter
left unset sends nothing to the chart, so the chart's own default applies. For a chart setting with no parameter, the
hidden `values` parameter passes
[chart values](https://github.com/projectcapsule/capsule/blob/v0.16.0/charts/capsule/values.yaml) as they are. They
override what the parameters set. Nothing checks them, so use it at your own risk.

`users` is who Capsule counts as a tenant user: the group `projectcapsule.dev` by default. Only a user can own a
tenant, or create a namespace in one. `administrators` may put any namespace in any tenant, and move one between
tenants; it's empty by default, and [KubeVela and Capsule](#kubevela-and-capsule) has why it should stay that way.

`forceTenantPrefix=true` makes every tenant's namespaces start with the tenant's name, such as `payments-dev`, so two
tenants can't race for the same name. `protectedNamespaceRegex` keeps namespaces matching it out of every tenant.

`proxy.enabled=true` adds capsule-proxy, which lets a tenant owner list what's cluster-scoped and theirs, such as
their own namespaces, which Kubernetes RBAC can't grant. Point their kubeconfig at its Service, or at `proxy.ingressHost`
through an Ingress that passes TLS through. KubeVela and VelaUX don't use it.

`monitoring=true` adds a ServiceMonitor for each controller, which needs the prometheus addon.

Already running Capsule, from a `helm install`, your own Argo CD Application or a Flux HelmRelease?
[Already running capsule?](/addons/catalog/capsule/already-running) has what the addon does with it, what it
refuses, and how to hand it over.

### Keep Capsule running

Capsule's webhooks fail closed. While no Capsule controller answers:

- nobody can create, label or delete a namespace anywhere on the cluster, so neither can another addon, or an
  Application that makes one;
- nothing can be written in any tenant's namespaces;
- nothing anywhere can be scaled through the `scale` subresource, which is what `kubectl scale` and the
  HorizontalPodAutoscaler use.

So run `replicas=2 highAvailability=true` on any cluster that matters: each controller gets two replicas and a
PodDisruptionBudget, so draining a node never takes both.

```shell
vela addon enable capsule replicas=2 highAvailability=true
```

If Capsule is down anyway, `kubectl scale` won't bring it back. Patch the replicas instead:

```shell
kubectl -n capsule-system patch deployment capsule-controller-manager capsule-replications-controller-manager \
  --type=merge -p '{"spec":{"replicas":1}}'
```

## Tenants

A platform team writes the tenants, in an Application of its own. This one gives `payments` to alice, with at most
three namespaces, a quota over all of them together, one storage class, and images from `docker.io/library` only:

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
        namespaceQuota: 3
        quotas:
          - name: compute
            hard:
              requests.cpu: "8"
              requests.memory: 16Gi
              persistentvolumeclaims: "10"
        storageClasses:
          allowed: [standard]
          default: standard
        registries: [docker.io/library, ghcr.io/acme]
```

An owner must also be a Capsule user. alice is, if she authenticates in the group `projectcapsule.dev`; otherwise
list her, or her group, in the addon's `users`. She can then create her namespaces herself:

```shell
kubectl create namespace payments-dev
```

Capsule puts it in `payments`, since that's her only tenant. Someone owning more than one names the tenant with the
`capsule.clastix.io/tenant` label, which is what the `capsule/v1alpha1/namespace` component writes.

The component is healthy once Capsule has the tenant ready, and its message counts the namespaces in it, against the
quota where there is one: "Ready, 1 of 3 namespaces".

Registries are prefixes of the image as written. `nginx:1.27` names no registry, so it matches none: allow
`docker.io/library` and write the image as `docker.io/library/nginx:1.27`.

For owners shared between tenants, such as an on-call group, write a `capsule/v1alpha1/tenant-owner` with labels,
and give each tenant the same labels in `ownerLabels`.

### Removing a tenant

Deleting a Tenant deletes every namespace in it, and everything in them. So the `tenant` component sets Capsule's
`preventDeletion`, on by default, and Capsule refuses to delete the Tenant. Remove the component, or delete its
Application, and KubeVela leaves the Tenant in place and keeps retrying, with Capsule's refusal on the Application:

```console
failed to delete resource capsule.clastix.io/Tenant/local//search: admission webhook
"tenants.validating.projectcapsule.dev" denied the request: tenant is protected and cannot be deleted
```

To really delete a tenant, and its namespaces, turn the guard off first, apply, and then remove the component:

```yaml
    - name: search
      type: capsule/v1alpha1/tenant
      properties:
        owners:
          - kind: User
            name: carol
        preventDeletion: false
```

Once the Application is being deleted, KubeVela refuses changes to it, so turn the guard off on the Tenant itself,
and the deletion finishes:

```shell
kubectl patch tenant.capsule.clastix.io payments --type=merge -p '{"spec":{"preventDeletion":false}}'
```

To keep a Tenant whatever happens to the Application, add a `garbage-collect` rule. It matches the type by its
installed name, `capsule-v1alpha1-tenant`, not as the component writes it:

```yaml
  policies:
    - name: keep-tenants
      type: garbage-collect
      properties:
        rules:
          - selector:
              componentTypes: [capsule-v1alpha1-tenant]
            strategy: never
```

## KubeVela and Capsule

Capsule decides by who asks. A tenant owner creating a namespace gets it in their tenant; anyone else gets a refusal,
or a namespace outside every tenant. KubeVela writes as its own ServiceAccount, unless it is told to write as the
Application's author, so how you run KubeVela decides what an Application can do in a tenant. There are two setups,
and each has a cost.

### KubeVela as itself

By default KubeVela applies everything as its own ServiceAccount, `kubevela-vela-core`, which Capsule counts as
neither a user nor an owner. So:

- An Application deploys into a tenant's existing namespace, and the tenant's rules hold: an image from a registry it
  doesn't allow, a storage class it doesn't allow, or more than its quota is refused, and the refusal shows on the
  Application.
- A `capsule/v1alpha1/namespace` component is refused: "namespace has tenant label "payments" but no Tenant
  ownerReference". The tenant's owners create its namespaces themselves.
- A plain Namespace, from `k8s-objects` or any other component, is created outside every tenant, and none of Capsule's
  rules reach it.

You could list KubeVela's ServiceAccount in the addon's `administrators`, as
`system:serviceaccount:vela-system:kubevela-vela-core`, and every `namespace` component would then work. Don't:
Capsule would take KubeVela's word for every one, so an Application in any namespace, written by anyone who can
write an Application, could put a namespace in any tenant, or move one out of it.

### KubeVela as the Application's author

With `--authentication-with-user`, KubeVela applies each Application as the user who wrote it. Capsule then sees
alice when alice's Application creates a namespace, so a `namespace` component lands in her tenant, and nobody else's
can. This is the setup to run when app teams write their own namespaces. Two things need setting up:

1. **The group pattern.** KubeVela passes on only the author's groups that `--authentication-group-pattern` matches,
   `kubevela:*` by default, so the group `projectcapsule.dev` never reaches Capsule, and alice reads as no Capsule
   user at all. Widen the pattern in vela-core's chart values:

   ```yaml
   authentication:
     enabled: true
     withUser: true
     groupPattern: "kubevela:*|projectcapsule.dev"
   ```

   Or list users by name, or by a `kubevela:` group, in the addon's `users`. Capsule's chart only grants
   `projectcapsule.dev` the right to create namespaces, so a user listed by name needs a ClusterRoleBinding to
   `capsule-namespace-provisioner` too.

2. **Reading namespaces.** KubeVela reads each object before it writes it, and a tenant owner may create namespaces
   but not read one that doesn't exist yet. Let Capsule's users read them:

   ```yaml
   apiVersion: rbac.authorization.k8s.io/v1
   kind: ClusterRole
   metadata:
     name: capsule-namespace-reader
   rules:
     - apiGroups: [""]
       resources: [namespaces]
       verbs: [get]
   ---
   apiVersion: rbac.authorization.k8s.io/v1
   kind: ClusterRoleBinding
   metadata:
     name: capsule-namespace-reader
   roleRef:
     apiGroup: rbac.authorization.k8s.io
     kind: ClusterRole
     name: capsule-namespace-reader
   subjects:
     - apiGroup: rbac.authorization.k8s.io
       kind: Group
       name: projectcapsule.dev
   ```

With both, alice's Application creates `payments-dev2` in `payments` and deploys into it, an Application of hers
aimed at another tenant's namespace is refused by Kubernetes RBAC, and bob, who owns no tenant, is refused by Capsule.

The cost: an Application that makes its own tenant namespace can't be deleted cleanly. Deleting it deletes the
namespace, and with it the role bindings that let the author see inside; KubeVela then gets "forbidden" rather than
"not found" for what was in it, and the Application stays, retrying. So keep tenant namespaces in an Application of
their own, and delete the namespace with `kubectl delete namespace` before the Application that made it.

The same pattern applies to every other Application, an addon's included: whoever enables an addon must still have
the rights to install it once their groups are filtered. A cluster admin who is one only through `system:masters`
isn't, once that group is dropped.

### Other clusters

On a cluster KubeVela reaches through `vela cluster join`, KubeVela as itself writes as the identity in that
cluster's credential, whoever wrote the Application. Capsule there sees that one identity, so a `namespace` component
dispatched to it is refused unless the credential's user is in that cluster's `administrators`, which hands every
Application on the hub that may target the cluster the same reach as in [KubeVela as itself](#kubevela-as-itself). The
`tenant` component needs nothing more. Enable the addon on the clusters that hold tenants with `clusters`; the
definitions go on the hub either way.

### Namespaces KubeVela doesn't make

KubeVela never creates the namespace a `topology` policy deploys into: it must exist already, or the deploy fails
with "namespaces "x" not found". VelaUX does create one when you add an environment with a new namespace, as its own
ServiceAccount, so it lands outside every tenant. Create the namespace as a tenant owner first, and point the
environment at it.

### Definitions for one tenant

A definition's `restrictions` can name the tenant through the label Capsule keeps on its namespaces, so only
Applications in that tenant's namespaces can use it:

```yaml
spec:
  restrictions:
    namespaceSelector:
      matchLabels:
        capsule.clastix.io/tenant: payments
```

Capsule refuses anyone but an administrator putting the label on a namespace by hand, so a tenant owner can't label
their way into another tenant's definitions.

## Disabling

```shell
vela addon disable capsule
```

Disabling is refused while any Application uses the addon's definitions: remove the tenants first, the way
[Removing a tenant](#removing-a-tenant) has it.

Disabling uninstalls Capsule. Capsule makes its webhook configurations itself, at run time, owned by its
CapsuleConfiguration, which the chart installs, so Kubernetes deletes them with it, and namespaces can be written as
before. It leaves, on every installer:

- Capsule's CRDs, and every tenant, quota and owner in them. Deleting the CRDs deletes every Tenant, and Kubernetes
  then deletes the namespaces they own: `preventDeletion` doesn't stop it, since Capsule is gone. Move what you want
  to keep first. To remove them:

  ```shell
  kubectl get crd -o name | grep 'capsule\.clastix\.io' | xargs kubectl delete
  ```

- What Capsule makes at run time: the `capsule-namespace-provisioner` ClusterRole and its binding, which still let
  everyone in `projectcapsule.dev` create namespaces, now outside any tenant, and `capsule-namespace-deleter`. The
  chart's uninstall hook deletes them, but on Flux and Argo CD it runs while Capsule is still up, which makes them
  again, and KubeVela's own installer doesn't run it at all. On the vela installer and Flux, the chart's hooks leave
  their own ClusterRoles and bindings too: `capsule:capsule:crds`, and on Flux `capsule-pre-delete`. Remove them all:

  ```shell
  kubectl delete clusterrolebinding capsule-namespace-provisioner capsule:capsule:crds capsule-pre-delete --ignore-not-found
  kubectl delete clusterrole capsule-namespace-provisioner capsule-namespace-deleter capsule:capsule:crds capsule-pre-delete --ignore-not-found
  ```

- The namespace, with Capsule's TLS Secret in it. Delete the Secret, or the namespace, before enabling the addon
  again with different `certificates`: Capsule won't take over a certificate cert-manager made, and stops. Once
  nothing else of yours is in the namespace, on each cluster the addon ran on:

  ```shell
  kubectl delete namespace capsule-system
  ```
