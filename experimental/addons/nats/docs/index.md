---
title: NATS
---

The nats addon runs [NATS](https://nats.io), a messaging system for services, edge and IoT, with JetStream for
streams and storage, plus [NACK](https://github.com/nats-io/nack), the controller that keeps JetStream objects in step
with Kubernetes. Apps declare the streams they publish to, the consumers they read with, the key-value and object
stores they keep state in, and the accounts they connect as, right beside themselves in their Application.

The addon's definitions are the `v1alpha1` API line of the `nats` crate, so an Application names each one in full, as
`nats/v1alpha1/stream`; the installed definition is `nats-v1alpha1-stream`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each
has its own reference page, linked from the [addon's overview](/addons/catalog/nats/).

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable nats
```

This installs two charts from `https://nats-io.github.io/k8s/helm/charts/` into `nats`, on every cluster, or the
ones `clusters` names: `nats` `2.15.3`, one NATS server with JetStream on a 10Gi volume, and then `nack` `0.36.0`,
NACK in control-loop mode, connected to it at `nats://nats.nats.svc:4222`. Check they are running:

```shell
vela status addon-nats -n vela-system
```

The addon needs KubeVela 1.12 or later, and Kubernetes 1.33 or later. `chartInstall=false` installs the definitions
alone, for a cluster that already runs NATS and NACK some other way. NACK must run in control-loop mode
(`--control-loop`) for `key-value`, `object-store` and `account`: in its default legacy mode it takes up streams and
consumers alone, and leaves the rest waiting.

`version` takes an exact NATS chart version, from `2.12.1`, which is the NATS server's version too: the chart took
the server's numbering from 2.12.1. Upgrade a minor at a time, and from the newest patch of the one you run: NATS 2.12
and later take streams a newer server wrote offline after a downgrade, and NATS's
[2.15 upgrade guide](https://docs.nats.io/release-notes/upgrade-to-2.15) asks for 2.14.7 or later before 2.15.
The addon refuses a skipped minor (2.12 to 2.14 is allowed, as 2.13 was never released) and any downgrade, but can't
tell 2.14.6 from 2.14.7, so check the patch yourself. `nackVersion` moves NACK on its own line.

### CRDs

A Job applies NACK's CRDs from the `nats-io/k8s` repository at the `nack` chart's tag, before either chart, on every
installer, so they move with `nackVersion`; the chart's `crds/` folder never upgrades. `crdsURL` points the Job at a
mirror holding the same layout, for clusters that can't reach GitHub.

### Installing with Flux or Argo CD

`installWith=flux` installs each chart as a Flux HelmRelease, NACK's waiting for NATS's, and needs the fluxcd addon
4.0.0 or later; `installWith=argo` writes an Argo CD Application per chart, and needs the argocd addon 1.0.0 or later.
Both are in the experimental registry, and the addon enables either dependency when it is missing; an older one
already enabled is refused. The addon waits until Flux or Argo CD has both charts running before it reports healthy.

```shell
vela addon enable nats installWith=flux
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/nats/parameters) page. For a chart
setting with no parameter, the hidden `values` parameter passes chart values as they are, keyed by chart, `nats` or
`nack`. They override what the parameters set. The `nats` chart's values are in its
[values.yaml](https://github.com/nats-io/k8s/blob/nats-2.15.3/helm/charts/nats/values.yaml), with leafnodes,
gateways, MQTT, operator mode and server limits such as `max_payload` under `config`; NACK's are in its
[values.yaml](https://github.com/nats-io/k8s/blob/nack-0.36.0/helm/charts/nack/values.yaml). Nothing checks them, so
use it at your own risk.

`replicas` runs a cluster of servers: 1, or an odd number from 3. JetStream needs a majority of its servers up, so
an even number gains nothing over the odd one below it, and two lose JetStream when either goes. A stream with
`replicas: 3` needs three servers. Pick it before anything you'd miss is in JetStream: going from one server to a
cluster starts JetStream again empty, as a lone server's streams don't carry into a cluster. NACK makes the streams,
buckets and stores again, with no messages in them.

`storage` sizes each server's volume, or keeps JetStream in memory, which is faster and lost on restart. Set it at
install: a StatefulSet's volumes can't change, so a later `storage` change fails the upgrade with `updates to
statefulset spec for fields other than ... are forbidden`. To grow the volumes, resize each claim (where its
StorageClass allows), then delete the StatefulSet alone, which leaves the servers running, and upgrade again:

```shell
kubectl patch pvc nats-js-nats-0 -n nats -p '{"spec":{"resources":{"requests":{"storage":"20Gi"}}}}'
kubectl delete statefulset nats -n nats --cascade=orphan
vela addon upgrade nats storage.size=20Gi
```

`websocket` opens port 8080 for browser clients, and
`natsBox` runs a pod with the `nats` CLI.

`server=false` runs NACK alone, against a NATS you already run, at `natsURL`. With one chart, `releaseName` can name
a NACK release to take over.

Already running NATS or NACK, from a `helm install`, your own Argo CD Application or a Flux HelmRelease?
[Already running nats?](/addons/catalog/nats/already-running) has what the addon does with them, what it refuses,
and how to hand them over. A plain `helm install nats` and `helm install nack` in `nats`, as NATS's own docs write
them, are taken over in place; a NACK in legacy mode moves to control-loop mode, and its streams and consumers carry
on as they were. A `nats` release with JetStream off, or a different volume size, can't be taken over as it is, for
the same reason `storage` can't change: delete its StatefulSet with `--cascade=orphan` first, as above.

## Auth

With no `auth`, the server takes any client, as NATS does by default. For anything shared, turn on accounts and
users. They live in a Secret in the addon's namespace on each cluster, key `auth.conf`, a NATS config fragment, which
the addon includes into the server's config. The Secret is the contract: make it before enabling, by hand or by
GitOps, and the servers reload it when it changes, without a restart.

```text
accounts {
  SYS: { users: [{user: sys, password: "$2a$11$..."}] }
  SHOP: {
    jetstream: enabled
    users: [{user: shop, password: "$2a$11$..."}]
  }
}
system_account: SYS
```

```shell
kubectl create secret generic nats-auth -n nats --from-file=auth.conf
vela addon enable nats auth.secret=nats-auth
```

Turn auth on before making streams. Streams made without it sit in NATS's default account, which accounts don't carry
over: with auth on, the servers fail their health check (`could not be recovered`) until those streams' folders,
under `/data/jetstream/$G` on each server, are moved aside.

Write passwords as bcrypt hashes (`nats server passwd` makes one), or use NKeys or a JWT resolver through `values`.
See [Securing NATS](https://docs.nats.io/running-a-nats-service/configuration/securing_nats) for the format.

With auth on, NACK has no user of its own, so every stream, consumer and store names an `account`: an `account`
component in the same namespace, naming the Secret NACK connects with. The Secret holds a creds file, a user and
password, a token or an NKey seed, and NACK reads it by name.

## Messaging for an app

The `shop` team keeps its NATS user in a Secret, declares the account and the stream, and runs a worker that reads it
through a durable consumer:

```shell
kubectl create secret generic shop-nats -n shop --from-literal=username=shop --from-literal=password=...
```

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
          user:
            secret: shop-nats
    - name: orders
      type: nats/v1alpha1/stream
      dependsOn: [shop]
      properties:
        name: ORDERS
        subjects: ["orders.>"]
        maxAge: 72h
        account: shop
    - name: order-worker
      type: webservice
      dependsOn: [orders]
      properties:
        image: ghcr.io/example/order-worker:1.0.0
      traits:
        - type: nats/v1alpha1/consumer
          properties:
            stream: ORDERS
            filterSubjects: ["orders.created"]
            maxDeliver: 5
            account: shop
```

The worker finds `NATS_STREAM=ORDERS` and `NATS_CONSUMER=order-worker` in its environment, and pulls from it. Each
status says what NACK made, or NATS's own error when it couldn't, such as a stream with more replicas than servers:

```shell
vela status shop-nats -n shop
```

The crate's definitions:

| Definition | Type | What it is |
| --- | --- | --- |
| [`stream`](/addons/catalog/nats/definitions/nats-v1alpha1-stream) | Component | A JetStream stream |
| [`consumer`](/addons/catalog/nats/definitions/nats-v1alpha1-consumer) | Trait | A durable consumer for the workload, named in its environment |
| [`key-value`](/addons/catalog/nats/definitions/nats-v1alpha1-key-value) | Component | A key-value bucket |
| [`object-store`](/addons/catalog/nats/definitions/nats-v1alpha1-object-store) | Component | An object store |
| [`account`](/addons/catalog/nats/definitions/nats-v1alpha1-account) | Component | The credentials NACK connects with for a namespace's objects |
| [`connection`](/addons/catalog/nats/definitions/nats-v1alpha1-connection) | Source | How to reach the addon's NATS |

Streams, key-value and object stores are kept in NATS when their component or Application goes, with every message
in them: deleting an Application by mistake loses nothing. Set `keep: false` to delete them with it. A consumer always
goes with its workload.

### Connecting

The `connection` source gives an app the server's address, over TLS when the server serves it, and with `account`,
the name of the Secret its credentials are in. It never reads a credential:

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
          - name: NATS_USER
            valueFrom:
              secretKeyRef:
                name: '$(source.nats.credentialsSecret)'
                key: username
          - name: NATS_PASSWORD
            valueFrom:
              secretKeyRef:
                name: '$(source.nats.credentialsSecret)'
                key: password
```

Its `monitorEndpoint` is what KEDA's NATS JetStream scaler reads pending messages from, so the worker above can scale
on its consumer's backlog with the keda addon:

```yaml
      traits:
        - type: keda/v1alpha1/autoscaler
          properties:
            minReplicas: 1
            maxReplicas: 10
            triggers:
              - name: backlog
                type: nats-jetstream
                natsServerMonitoringEndpoint: '$(source.nats.monitorEndpoint)'
                account: SHOP
                stream: ORDERS
                consumer: order-worker
                lagThreshold: 100
```

Dapr's `pubsub.jetstream` component, from the dapr addon, takes the same `url`.

## Credentials

No definition takes a credential's value, and neither does the addon. The server's users are in the `auth` Secret,
each app's in a Secret in its own namespace, which the `account` component and the `connection` source name. That
keeps them out of the Application, and out of what KubeVela records about the objects it applies.

## Monitoring

With the prometheus addon installed, `monitoring=true` runs NATS's Prometheus exporter beside each server, with a
PodMonitor for it, which Prometheus picks up.

## Multiple clusters

NATS, NACK and their CRDs install on every cluster the addon runs on, each its own NATS, so a stream deploys to
whichever cluster its Application's topology names, beside the apps on that cluster. Joining them into one NATS, with
leafnodes or gateways, is set through `values`. The `connection` source reads the hub, so it finds the hub's NATS; on
another cluster, write the address by hand: `nats://nats.nats.svc:4222`.

## Disabling

```shell
vela addon disable nats
```

It's refused while Applications use the addon's definitions; `--force` disables it anyway. Delete those Applications
first: NACK deletes what it made in NATS (unless kept) and lets their objects go. Disabling uninstalls NACK, then
NATS. It leaves, on every installer:

- NACK's CRDs, and every Stream, Consumer, KeyValue, ObjectStore and Account still in them. With NACK gone, nothing
  clears their finalizers, so deleting one, or its namespace, hangs. Clear them, then delete them:

  ```shell
  for k in streams consumers keyvalues objectstores accounts; do
    kubectl get "$k.jetstream.nats.io" -A -o jsonpath='{range .items[*]}{.metadata.namespace} {.metadata.name}{"\n"}{end}' |
      while read -r ns n; do
        kubectl patch "$k.jetstream.nats.io" "$n" -n "$ns" --type=merge -p '{"metadata":{"finalizers":null}}'
      done
  done
  kubectl get crd -o name | grep jetstream.nats.io | xargs kubectl delete
  ```

- The servers' volumes, with every message and value JetStream held, one claim per server:

  ```shell
  kubectl delete pvc -n nats -l app.kubernetes.io/name=nats
  ```

- The namespace. Once nothing else of yours is in it, on each cluster the addon ran on:

  ```shell
  kubectl delete namespace nats
  ```
