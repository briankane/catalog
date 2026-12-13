## Example

Uploads of up to 50 MB, and a report endpoint that can take two minutes to answer:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: shop
      type: webservice
      properties:
        image: stefanprodan/podinfo:6.9.2
        ports:
          - port: 9898
            expose: true
      traits:
        - type: gateway-api/v1alpha1/http-route
          properties:
            gateway: edge
            gatewayNamespace: gateway-infra
            rules:
              - path: /
                port: 9898
        - type: nginx/v1alpha1/route-settings
          properties:
            maxBodySize: 50m
            readTimeout: 120s
```

The body settings render a ClientSettingsPolicy, the timeouts and buffering a ProxySettingsPolicy, each only when one
of its settings is given, and each named after the component. Sizes and durations are NGINX's, not Kubernetes' or
Go's: `50m` is 50 megabytes, and `120s` or `2m` are durations, but `1m30s` is refused.

## From ingress-nginx

| ingress-nginx annotation | route-settings |
| --- | --- |
| `nginx.ingress.kubernetes.io/proxy-body-size: 50m` | `maxBodySize: 50m` |
| `nginx.ingress.kubernetes.io/client-body-buffer-size: 16k` | `bodyBufferSize: 16k` |
| `nginx.ingress.kubernetes.io/proxy-connect-timeout: "5"` | `connectTimeout: 5s` |
| `nginx.ingress.kubernetes.io/proxy-read-timeout: "120"` | `readTimeout: 120s` |
| `nginx.ingress.kubernetes.io/proxy-send-timeout: "120"` | `sendTimeout: 120s` |
| `nginx.ingress.kubernetes.io/proxy-buffering: "off"` | `buffering: false` |

ingress-nginx's timeouts are bare seconds; here they carry their unit.

## Health

The trait is as healthy as the worse of its two policies: it waits until NGINX Gateway Fabric reports on each, and
shows the first refusal, naming the policy. Its details list each setting as applied.
