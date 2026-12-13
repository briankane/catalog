The trait annotates the pods for the addon's agent injector, which adds an OpenBao agent to each one. The agent signs
in with the pod's service account and writes each secret to `/vault/secrets/<name>` before the app's containers start,
then keeps the files current while the pod runs. Nothing the trait writes holds a secret value, and no Kubernetes
Secret is made, so the values never pass through KubeVela or etcd.

With the default role `apps`, a pod reads only its own namespace's folder, `secret/apps/<namespace>/`, so `key: db`
in `shop` is `secret/apps/shop/db`. Put the secret there first, as the admin (see the
[guide](/addons/catalog/openbao/guide#writing-secrets)). For anything else, give a `path` and a `role` of yours that
may read it.

The trait's status says what it asked for: how many secrets, which role, and each name with its key or path. It
can't see the pods. A read the role isn't allowed shows as the pod stuck in `Init`, and the reason is in the agent's
log:

```shell
kubectl -n shop logs deploy/shop-api -c vault-agent-init
```

Jobs and CronJobs, and any workload with `initOnly`, get the secrets once, before the app starts, with no agent left
running beside it.

## Examples

Writes the `db` secret from the `shop` namespace's folder to `/vault/secrets/db`.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-api
  namespace: shop
spec:
  components:
    - name: shop-api
      type: webservice
      properties:
        image: nginx:1.29-alpine
        ports:
          - port: 80
      traits:
        - type: openbao/v1alpha1/agent-inject
          properties:
            secrets:
              - name: db
                key: db
```

The file holds the secret's data as the agent prints it by default. A `template` writes it in the shape the app
reads, here an env file a start script can source, with each value from the secret's data:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-worker
  namespace: shop
spec:
  components:
    - name: shop-worker
      type: worker
      properties:
        image: busybox:1.37
        cmd: ["sh", "-c", ". /vault/secrets/db.env && echo connected as $DB_USER && sleep 3600"]
      traits:
        - type: openbao/v1alpha1/agent-inject
          properties:
            initOnly: true
            secrets:
              - name: db.env
                key: db
                template: |
                  {{- with secret "secret/data/apps/shop/db" -}}
                  export DB_USER="{{ .Data.data.username }}"
                  export DB_PASSWORD="{{ .Data.data.password }}"
                  {{- end }}
```

The template names the secret's full API path, `secret/data/apps/<namespace>/<key>`, since the agent reads it as it
stands.
