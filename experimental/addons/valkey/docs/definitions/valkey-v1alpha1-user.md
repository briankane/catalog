The component makes an ACL user of a Valkey in the same namespace, for one application, with only the keys,
channels and commands it is granted. By default it reads and writes every key, without the admin and dangerous
commands; `+@all`, `+@admin` and `+@dangerous` need `allowAdmin`.

Its password is one the operator generates into a Secret named `<component>-valkey-user`, beside the username, host, port
and a connection URI, or one from a Secret `password` names. The component never holds it. `username` can't be
`default`, which is the Valkey's own.

The status is healthy once every node of the Valkey runs the user, and says why when Valkey refuses its rules. Its
details give the `username`, the `secret` and the `cluster`.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-cache
  namespace: valkey
spec:
  components:
    - name: cache
      type: valkey/v1alpha1/cluster
    - name: catalog-reader
      type: valkey/v1alpha1/user
      properties:
        cluster: cache
        keys:
          - "%R~catalog:*"
        commands:
          - "+@read"
          - "-@dangerous"
```
