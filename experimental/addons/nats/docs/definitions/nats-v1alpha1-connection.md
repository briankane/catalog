The source gives an Application how to reach the addon's NATS: `url`, the client address, `tls://` when the server
serves TLS; `websocketURL` with the addon's `websocket` on; `monitorURL` and `monitorEndpoint`, the monitoring
address, the second as KEDA's NATS JetStream scaler takes it; `ready`, whether every server is up; `replicas` and
`version`.

With `account`, an `account` component in the Application's namespace, it also gives `credentialsSecret` and
`credentialsKind`: the name of the Secret NACK connects with, and what is in it, for the app to read too. It never
reads a credential itself.

It reads the hub, so it finds the hub's NATS. On another cluster, write the address by hand:
`nats://nats.nats.svc:4222`.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: storefront
  namespace: shop
  annotations: {app.oam.dev/cel-expressions: "true"}
spec:
  sources:
    - name: nats
      type: nats/v1alpha1/connection
      properties:
        account: shop
  components:
    - name: storefront
      type: webservice
      properties:
        image: ghcr.io/example/storefront:1.0.0
        env:
          - name: NATS_URL
            value: '$(source.nats.url)'
          - name: NATS_CREDS_SECRET
            value: '$(source.nats.credentialsSecret)'
```
