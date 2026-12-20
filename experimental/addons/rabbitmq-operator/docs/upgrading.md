---
title: Upgrading from 1.x
---

The rabbitmq-operator addon 1.x installed Bitnami's `rabbitmq-cluster-operator` chart 3.2.2 through Flux: cluster-operator
2.1.0 and messaging-topology-operator 1.10.0 in the namespace its `namespace` parameter named, on every cluster, with
RabbitMQ 3.10 as the default broker. 2.0.0 installs RabbitMQ's own manifests at cluster-operator 2.23.3 instead, in
`rabbitmq-system`. Bitnami no longer serves the images 1.0.0 named from `docker.io/bitnami`: 1.0.1 moved the operators
to `docker.io/bitnamilegacy`, and the upgrade moves your brokers there too, so a restarted pod can pull its image.

## What the upgrade does

```shell
vela addon upgrade rabbitmq-operator migration.enabled=true
```

Without `migration.enabled=true`, the upgrade refuses, saying why, and changes nothing. With it, before the new
operators start:

| Step | What it does |
| --- | --- |
| `clusters-covered` | Refuses if 1.x installed the operator on a cluster `clusters` doesn't list (1.x went on every cluster; 2.0.0 goes on the hub unless told otherwise), as the upgrade would take the operator away from that cluster's brokers |
| `legacy-clusters` | Refuses while a RabbitmqCluster runs RabbitMQ older than 4.2.4, which the new operator can't run, unless it's paused already or `pause-legacy` is on |
| `pause-legacy` | Labels each such cluster `rabbitmq.com/pauseReconciliation=true`, so the new operator leaves it as it is: StatefulSet, pods and data |
| `legacy-images` | Points those clusters' StatefulSets at `docker.io/bitnamilegacy`, restarting each one's pods once, at the same version |
| `retire-1x` | Deletes 1.x's HelmRelease, so Flux uninstalls both old operators and their webhook, and waits until they've gone. The CRDs stay, and the new operators take them over |

A cluster already on RabbitMQ 4.2.4 or later isn't paused: the new operator adopts it and restarts it once. 1.x's
namespace stays, in case a broker runs there.

`migration.pause-legacy=false` and `migration.legacy-images=false` turn those steps off, for clusters you've moved
already. `clusters` keeps its 1.x meaning, so `clusters='{local,spoke-1}'` keeps the operator where 1.x had it.
An upgrade keeps the parameters an earlier try set, so after a try with one of them off, turn it back on by name:
`vela addon upgrade rabbitmq-operator migration.enabled=true migration.pause-legacy=true`.

## Moving a paused cluster to RabbitMQ 4.4

RabbitMQ reaches 4.x in place only from 3.13, through every minor between, so a 3.10 broker moves to a new cluster
instead, beside it: RabbitMQ's own blue/green path.

1. Make a new cluster on 4.4 beside the old one, with the `rabbitmq_shovel` plugin:

   ```yaml
   apiVersion: core.oam.dev/v1beta1
   kind: Application
   metadata:
     name: broker-44
     namespace: rabbitmq
   spec:
     components:
       - name: events-44
         type: rabbitmq-operator/v1alpha1/cluster
         properties:
           version: "4.4"
           replicas: 3
           plugins:
             - rabbitmq_shovel
   ```

2. Copy the old broker's definitions (vhosts, queues, exchanges, bindings, users) into the new one:

   ```shell
   kubectl exec -n rabbitmq events-server-0 -- rabbitmqctl export_definitions /tmp/definitions.json
   kubectl cp rabbitmq/events-server-0:/tmp/definitions.json definitions.json
   kubectl cp definitions.json rabbitmq/events-44-server-0:/tmp/definitions.json
   kubectl exec -n rabbitmq events-44-server-0 -- rabbitmqctl import_definitions /tmp/definitions.json
   ```

   Or declare them as `vhost`, `queue`, `exchange` and `user` components on the new cluster.

3. Make a Secret holding both brokers' AMQP URIs, `srcUri` for the old and `destUri` for the new, by hand so neither
   password passes through an Application, and label it for the topology operator, which refuses any other:

   ```shell
   kubectl create secret generic move-events-uris -n rabbitmq \
     --from-literal=srcUri="amqp://$OLD_USER:$OLD_PASSWORD@events.rabbitmq.svc" \
     --from-literal=destUri="amqp://$NEW_USER:$NEW_PASSWORD@events-44.rabbitmq.svc"
   kubectl label secret move-events-uris -n rabbitmq rabbitmq.com/topology-operator=true
   ```

4. Point the publishers at the new cluster, then shovel what's left in each old queue across:

   ```yaml
   apiVersion: core.oam.dev/v1beta1
   kind: Application
   metadata:
     name: move-events
     namespace: rabbitmq
   spec:
     components:
       - name: move-orders
         type: rabbitmq-operator/v1alpha1/shovel
         properties:
           cluster:
             name: events-44
           uriSecret: move-events-uris
           source:
             queue: orders
           destination:
             queue: orders
   ```

5. Point the consumers at the new cluster once each old queue is empty, then delete the shovels and the old cluster:
   turn its `deletionProtection` off first, or, for a cluster the old `rabbitmq-operator` component type made, remove
   its `rabbitmq.oam.dev/deletion-protection` label if you set one.

## The old component type

The 1.x `rabbitmq-operator` component type stays installed, deprecated. Its `image` defaults to empty, which lets the
operator pick its own default, so an unpaused cluster made with it would move to the operator's RabbitMQ on the next
operator upgrade. Set its `image`, or move the cluster to `rabbitmq-operator/v1alpha1/cluster`.
