The component tells NACK how to connect for the streams, consumers and stores in its namespace that name it as their
`account`: with the credentials in a Secret, and to which servers. It's what makes them work once the addon's `auth`
is on, since NACK has no user of its own there.

`credentials` picks one kind: a creds file (`creds`, as `nsc` or Synadia Cloud write it), a user and password
(`user`), a token (`token`) or an NKey seed (`nkey`), each a Secret in the Application's namespace and the keys in it.
NACK reads the Secret by name; its values never pass through the Application. `servers` and `tls` point at a NATS
that isn't the addon's.

NACK takes an account up without connecting, so a wrong password shows on the objects using it, not here. Its status
says which Secret NACK connects with; deleting it waits until nothing names it. Its details give the kind of
credential, the Secret and the servers.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-nats
  namespace: shop
spec:
  components:
    - name: shop
      type: nats/v1alpha1/account
      properties:
        credentials:
          creds:
            secret: shop-nats-creds
```
