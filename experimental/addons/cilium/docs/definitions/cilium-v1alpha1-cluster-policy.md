The component writes a CiliumClusterwideNetworkPolicy named after the component, over the pods in the namespaces it
names (`namespaces`), selects by label (`namespaceLabels`) or every namespace (`allNamespaces`), narrowed by
`podLabels` if set. Its rules take the same peers as the `network-policy` trait, apart from an app's components; a
`pods` peer without a namespace means pods in any namespace.

`kube-system` and `vela-system` are always left out, whatever the selection, so a baseline can't cut the cluster's DNS
or KubeVela off. `exemptNamespaces` replaces that list; set it to `[]` only when you mean to cover them.

## Example

A restricted zone: the namespaces labelled `policy=restricted` take traffic only from each other, and reach each other
and the internet on 443, with DNS kept open.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: baselines
  namespace: platform
spec:
  components:
    - name: restricted-zone
      type: cilium/v1alpha1/cluster-policy
      properties:
        namespaceLabels:
          policy: restricted
        ingress:
          - from:
              namespaceLabels:
                policy: restricted
        egress:
          - to:
              namespaceLabels:
                policy: restricted
          - to:
              entities: [world]
            ports:
              - port: 443
```

Label a namespace into the zone with `kubectl label namespace payments policy=restricted`. Cilium's policies add up,
so an app in the zone can still open more with its own `network-policy` trait: the baseline is a floor, not a ceiling.

## Status

Healthy once Cilium's operator has validated the policy, with a message saying what it covers and allows. A policy the
operator refuses is unhealthy, with Cilium's message.

The policy is cluster scoped, so VelaUX's resource graph shows nothing under the component: `vela status baselines -n
platform --tree` lists it.

## Name it carefully

The policy is named after the component, whichever Application it's in, and covers namespaces other teams own. Prefix
the component's name with something of your own, and keep the component in a namespace app teams can't write to.
