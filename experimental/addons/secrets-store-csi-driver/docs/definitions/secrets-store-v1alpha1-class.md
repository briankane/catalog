The component writes one SecretProviderClass, named after itself, from `source`, for the workloads in its namespace to
mount by name with the [volume trait](/addons/catalog/secrets-store-csi-driver/definitions/secrets-store-v1alpha1-volume)'s
`source.existing`. It suits a class several workloads share, or one a platform team writes once per namespace for app
teams to mount without knowing where the secrets live.

A SecretProviderClass has no status of its own: the component is healthy once applied, and a mount that fails shows
on the pod that mounts it.

## Examples

A class holding the shop database's credentials, and an orders service mounting it:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-shared
  namespace: shop
spec:
  components:
    - name: shop-db
      type: secrets-store/v1alpha1/class
      properties:
        source:
          openbao:
            objects:
              - name: username
                key: db
                field: username
              - name: password
                key: db
                field: password
    - name: orders
      type: webservice
      properties:
        image: busybox:1.37
        cmd: ["sleep", "infinity"]
      traits:
        - type: secrets-store/v1alpha1/volume
          properties:
            source:
              existing:
                class: shop-db
```
