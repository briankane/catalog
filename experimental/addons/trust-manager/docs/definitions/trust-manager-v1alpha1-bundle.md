The component makes one Bundle, named after the component. A Bundle is cluster scoped, so the name is the cluster's
to share: trust-manager writes a ConfigMap of that name, holding the PEM bundle under `key` (`trust-bundle.pem` by
default), into every namespace, or the ones `namespaces` picks. A ConfigMap of that name already in a namespace is
taken over and owned by the Bundle, so deleting the component deletes it there, whatever else it held. Give it a name
no app uses for its own configuration.

Sources are read from trust-manager's trust namespace, `cert-manager` unless the addon's `trustNamespace` says
otherwise: ConfigMaps and Secrets by name or by labels, each with the `key` holding the certificates or
`includeAllKeys`, plus the public roots with `defaultCAs`. No certificate is written into the Application.

The component is healthy once trust-manager has synced its latest change. When a source is missing, the status says
where trust-manager looked. A Secret target needs the Bundle's name in the addon's `secretTargets` first, and the
status says so. A component that stays waiting is on a cluster with no trust-manager.

## Examples

Your organisation's root from a cert-manager CA, with the public roots, into namespaces labelled `trust: org`:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: org-trust
  namespace: platform
spec:
  components:
    - name: org-roots
      type: trust-manager/v1alpha1/bundle
      properties:
        defaultCAs: true
        secrets:
          - name: org-ca
            key: ca.crt
        namespaces:
          matchLabels:
            trust: org
```

Every ConfigMap labelled as a partner root, with a JKS copy for Java apps, into every namespace:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: partner-trust
  namespace: platform
spec:
  components:
    - name: partner-roots
      type: trust-manager/v1alpha1/bundle
      properties:
        configMaps:
          - selector:
              matchLabels:
                trust.example.com/partner: "true"
            includeAllKeys: true
        jks: {}
```
