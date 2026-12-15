The trait writes a SecretProviderClass named `<component>-secrets` from `source`, adds a CSI volume of it to the pod
template (a CronJob's through its job template), and mounts it read-only at `mountPath` in each of the component's
containers, or those `containers` names. Each object becomes one file there, named after the object, or its `alias`.
With `source.existing` it writes no class and mounts the one named, such as a
[class component](/addons/catalog/secrets-store-csi-driver/definitions/secrets-store-v1alpha1-class)'s.

The class holds names, paths and identities, never a value. The provider fetches the values when the pod starts, as
the pod's own service account, so a pod can read only what that service account is allowed to: with the
[openbao addon](/addons/catalog/openbao/guide)'s `apps` role, its own namespace's folder. The provider named in
`source` must be installed, through the addon's `providers`, or the pod waits in `ContainerCreating`.

`key` on an OpenBao object reads from the namespace's own folder of the openbao addon's store: `key: db` in `shop`
reads `secret/data/apps/shop/db`. `path` reads any other path, written as OpenBao's API takes it, with `data/` after
the mount for a key-value store of version 2.

`secrets` has the driver also write Kubernetes Secrets from the mounted objects, for environment variables. It needs the
addon's `syncSecret`; without it the driver may not write them, and a pod reading one waits. A synced Secret is there
only while a pod mounts the class.

A trait's status sees only what it rendered, never the pods it patched, so it says what it mounts rather than whether
the mount worked. A failed mount shows on the pod: `kubectl describe pod` gives the provider's error in a
`FailedMount` event, and `kubectl get secretproviderclasspodstatuses -n <namespace>` lists each mount that worked.

## Examples

A storefront reading its database password from the openbao addon's store, as `/mnt/secrets-store/password`:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: storefront
      type: webservice
      properties:
        image: busybox:1.37
        cmd: ["sleep", "infinity"]
      traits:
        - type: secrets-store/v1alpha1/volume
          properties:
            source:
              openbao:
                objects:
                  - name: password
                    key: db
                    field: password
```

A checkout service on AKS reading a secret and a certificate from Azure Key Vault, signing in with Microsoft Entra
Workload ID. The pods' service account must be federated with the managed identity the client ID names:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: checkout
  namespace: shop
spec:
  components:
    - name: checkout
      type: webservice
      properties:
        image: busybox:1.37
        cmd: ["sleep", "infinity"]
      traits:
        - type: secrets-store/v1alpha1/volume
          properties:
            source:
              azure:
                vaultName: shop-kv
                tenantId: 00000000-0000-0000-0000-000000000001
                clientId: 00000000-0000-0000-0000-000000000002
                objects:
                  - name: payments-api-key
                  - name: checkout-tls
                    type: cert
                    alias: tls.crt
```

A report Job on EKS reading a Secrets Manager secret, written to a Kubernetes Secret as well for its environment. It
needs the addon's `syncSecret`:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: reports
  namespace: shop
spec:
  components:
    - name: nightly
      type: cron-task
      properties:
        image: busybox:1.37
        schedule: "0 2 * * *"
        cmd: ["sh", "-c", "test -s /mnt/secrets-store/db.json"]
        env:
          - name: DB_URL
            valueFrom:
              secretKeyRef:
                name: reports-db
                key: url
      traits:
        - type: secrets-store/v1alpha1/volume
          properties:
            source:
              aws:
                region: eu-west-1
                objects:
                  - name: shop/reports/db
                    alias: db.json
            secrets:
              - name: reports-db
                keys:
                  - key: url
                    object: db.json
```
