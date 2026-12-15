# nats

[NATS](https://nats.io) is a messaging system for services, edge and IoT. This addon runs a NATS server with
JetStream, plus [NACK](https://github.com/nats-io/nack), the JetStream controller, so Applications can declare the
streams, consumers, key-value and object stores they use and the accounts they connect as.

It needs KubeVela 1.12 or later and Kubernetes 1.33 or later.

## Install

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable nats
```

This installs the `nats` chart (2.15.3) and the `nack` chart (0.36.0, in control-loop mode) into `nats`, on every
cluster, after a Job applies NACK's CRDs. `installWith=flux` or `installWith=argo` installs them with Flux or Argo CD
instead; `chartInstall=false` installs the definitions alone.

## Use

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders
  namespace: shop
spec:
  components:
    - name: orders
      type: nats/v1alpha1/stream
      properties:
        name: ORDERS
        subjects: ["orders.>"]
    - name: order-worker
      type: webservice
      properties:
        image: ghcr.io/example/order-worker:1.0.0
      traits:
        - type: nats/v1alpha1/consumer
          properties:
            stream: ORDERS
```

The guide, with auth, connecting apps, KEDA scaling and what disabling leaves, is in [docs/index.md](docs/index.md),
published at https://kubevela.io/addons/catalog/nats/guide.

## Disable

```shell
vela addon disable nats
```

NACK's CRDs, any of its objects still in them, and the servers' volumes stay behind; the guide lists how to clear
them.
