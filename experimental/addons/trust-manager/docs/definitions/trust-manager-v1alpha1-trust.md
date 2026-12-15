The trait adds a volume of the Bundle's ConfigMap, named `trust-bundle`, mounts it read-only at `mountPath` in each of
the component's containers (or those `containers` names), and sets each variable in `env` to the bundle file,
`SSL_CERT_FILE=/etc/trust-bundle/trust-bundle.pem` by default. The ConfigMap must be in the component's namespace,
which the Bundle's `namespaces` decides: until it is, the pods wait to start.

`SSL_CERT_FILE` replaces the trust store of Go, and of OpenSSL in its default setup, so if the app also reaches the
internet, the Bundle needs `defaultCAs: true`. Clients that ignore it take their own variable: curl built with a CA
file of its own reads `CURL_CA_BUNDLE`, as the first example sets, and `NODE_EXTRA_CA_CERTS` adds to Node's own roots. The whole directory is mounted, so a
changed bundle reaches running pods; an app that reads it only at start needs a restart to see it.

A trait's status sees only what it rendered, never the pods it patched, so the trait reports what it set rather than
whether the pods trust the bundle.

## Examples

A storefront that calls a payments service behind your private CA, with curl:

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
        image: curlimages/curl:8.11.1
        cmd: ["sleep", "infinity"]
      traits:
        - type: trust-manager/v1alpha1/trust
          properties:
            bundle: org-roots
            env:
              - SSL_CERT_FILE
              - CURL_CA_BUNDLE
```

A Node app, which adds the bundle to its own roots, mounting it in its main container only:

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
        image: node:22-alpine
        cmd: ["node", "-e", "setInterval(() => {}, 1000)"]
      traits:
        - type: trust-manager/v1alpha1/trust
          properties:
            bundle: org-roots
            env:
              - NODE_EXTRA_CA_CERTS
            containers:
              - checkout
```
