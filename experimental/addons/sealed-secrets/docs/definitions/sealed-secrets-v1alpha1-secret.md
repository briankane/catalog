The component makes one SealedSecret, in the Application's namespace, named `secretName` or else the component's
name. The sealed-secrets controller on the cluster decrypts it with that cluster's private key and writes a Secret of
the same name beside it, owned by the SealedSecret, so deleting the component deletes the Secret too (`keepSecret`
keeps it). Only ciphertext passes through KubeVela: the Application, its revisions and the ResourceTracker hold the
SealedSecret, never the Secret.

Seal each value with `kubeseal` against the cluster it will run on, for the name and namespace the Secret will have:

```shell
echo -n 's3cr3t' | kubeseal --raw --namespace shop --name db-credentials
```

Or seal a whole Secret and copy its `spec.encryptedData`:

```shell
kubectl create secret generic db-credentials -n shop --dry-run=client -o yaml \
  --from-literal=username=orders --from-literal=password='s3cr3t' |
  kubeseal -o yaml | yq .spec.encryptedData
```

`scope` must match the `--scope` the values were sealed with. With `strict`, the default, they decrypt only under
that name in that namespace, so a topology policy that moves the component to another namespace breaks them; seal
with `--scope namespace-wide` or `--scope cluster-wide` to loosen that.

The component is healthy once the controller has unsealed the latest change. When it can't, the status carries the
controller's own message; "no key could decrypt" nearly always means the values were sealed for another name,
namespace, scope or cluster, and the message says which to reseal for. A component that stays waiting is on a
cluster with no controller running. Its details list the key names, never the values, and VelaUX's resource tree
shows the Secret under the SealedSecret.

## Examples

A database password sealed for `db-credentials` in `shop`, read by a webservice:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: db-credentials
      type: sealed-secrets/v1alpha1/secret
      properties:
        encryptedData:
          username: AgBy3i4OJSWK+PiTySYZZA9rO43cGDEq7xh2KsdgPLvYXfBK0Ywh35DuoqKSwWt2tnpkIdJ6ex0Nvar1F3mQhbEkLM5nDlqYCt7u
          password: AgAWx8Ij3FcqU5rKzpH1lXuoFQ6YyjaIBvtR8tq0g2fzWdN4cKb2Pvwy+eHr7Jm9aDs1o5iLtUZQXyM0O3n6gVhEkR0pTqCs
    - name: storefront
      type: webservice
      properties:
        image: nginx:1.27-alpine
        env:
          - name: DB_PASSWORD
            valueFrom:
              secretKeyRef:
                name: db-credentials
                key: password
```

Sealed namespace-wide, so it unseals under any name in `shop`, with a connection URL built from the two values, the
Secret labelled for its team and kept if the component goes:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders-db
  namespace: shop
spec:
  components:
    - name: orders-db
      type: sealed-secrets/v1alpha1/secret
      properties:
        secretName: orders-db-url
        scope: namespace-wide
        encryptedData:
          username: AgCk8yR2mN4pQ7sT1vX3zB5dF7hJ9lL2nP4rT6vX8zB0dF2hJ4lN6pR8tV0xZ2bD4fH6jL8nP0rT2vX4zB6dF8hJ0lN2pR4t
          password: AgDm3xQ9wE5rT1yU7iO3pA9sD5fG1hJ7kL3zX9cV5bN1mQ7wE3rT9yU5iO1pA7sD3fG9hJ5kL1zX7cV3bN9mQ5wE1rT7yU3
        templateData:
          url: postgres://{{ .username }}:{{ .password }}@orders-db.shop:5432/orders
        labels:
          team: orders
        keepSecret: true
```
