---
title: RabbitMQ
---

The rabbitmq-operator addon installs RabbitMQ's own two operators:
[cluster-operator](https://github.com/rabbitmq/cluster-operator), which runs [RabbitMQ](https://www.rabbitmq.com/)
clusters on Kubernetes, and [messaging-topology-operator](https://github.com/rabbitmq/messaging-topology-operator),
which makes the vhosts, queues, exchanges, users and shovels inside them. Brokers and what's in them are components of
your Applications, so a team declares its queue, its user and its permissions beside the service that uses them, and no
password ever passes through an Application.

The addon's definitions are the `v1alpha1` API line of the `rabbitmq-operator` crate, so an Application names each one
in full, as `rabbitmq-operator/v1alpha1/cluster`; the installed definition is `rabbitmq-operator-v1alpha1-cluster`.
See [Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named.
Each has its own reference page, linked from the [addon's overview](/addons/catalog/rabbitmq-operator/).

| Definition | Type | What it makes |
| --- | --- | --- |
| `rabbitmq-operator/v1alpha1/cluster` | Component | A RabbitMQ cluster on a series you choose, with TLS, NetworkPolicies and deletion protection |
| `rabbitmq-operator/v1alpha1/vhost` | Component | A virtual host |
| `rabbitmq-operator/v1alpha1/queue` | Component | A queue: quorum by default, or classic or a stream |
| `rabbitmq-operator/v1alpha1/exchange` | Component | An exchange |
| `rabbitmq-operator/v1alpha1/binding` | Trait | Binds a queue to exchanges |
| `rabbitmq-operator/v1alpha1/policy` | Component | A policy over the queues or exchanges a pattern matches |
| `rabbitmq-operator/v1alpha1/user` | Component | A user and its permissions on each vhost |
| `rabbitmq-operator/v1alpha1/shovel` | Component | A shovel, moving messages from one broker to another |
| `rabbitmq-operator/v1alpha1/connection` | Source | How to reach a cluster: host, ports, TLS, readiness, the default user's Secret |

## Install

Both operators take their webhook certificates from cert-manager, so enable the cert-manager addon first. The addon is
in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable cert-manager
vela addon enable rabbitmq-operator                                 # both operators, clusters in namespace rabbitmq
vela addon enable rabbitmq-operator namespaces='{orders,payments}'  # clusters in namespaces of your own
vela addon enable rabbitmq-operator installOperator=false           # the definitions and policies alone
```

It installs cluster-operator 2.23.3 and messaging-topology-operator 1.20.6 in `rabbitmq-system`, from the manifests
RabbitMQ publishes with each release, and the 14 CRDs from a Job that reads the same manifests. Both images are on
`ghcr.io` and run on amd64 and arm64.

### Namespaces

The operators act only in the namespaces `namespaces` lists, `rabbitmq` by default: each operator's role is bound in
each of them, and neither can read a Secret anywhere else. The addon makes `rabbitmq` when it's listed; every other
namespace must exist before you enable, which the checks below make sure of. A topology component (a queue, a user)
can sit in a namespace of its own only if that namespace is listed too, as that's where the topology operator acts.

`namespaces='{"*"}'` runs the operators over every namespace, with their roles bound cluster-wide. That lets them read
every Secret in the cluster, so it's for a cluster only the platform team uses.

### Clusters

The operators go on the hub. `clusters` puts them on the clusters it names instead, such as `clusters='{local,spoke-1}'`.

### CRDs

The CRDs Job applies all 14 CRDs server-side, as the RabbitmqCluster CRD alone is past the size client-side apply can
annotate. Disabling the addon leaves them, and every RabbitmqCluster with them, so deleting the CRDs is a step of its
own:

```shell
kubectl get crd -o name | grep rabbitmq.com | xargs kubectl delete
```

`crdsURL` points the Job at a mirror of RabbitMQ's GitHub releases, holding
`cluster-operator/releases/download/v2.23.3/cluster-operator.yml` and
`messaging-topology-operator/releases/download/v1.20.6/messaging-topology-operator-with-certmanager.yaml`.

### The checks

Every enable, upgrade and parameter change runs two checks before anything is applied, and one after:

| Check | When | Refuses or waits with |
| --- | --- | --- |
| `existing-install` | before | another RabbitMQ operator on the cluster, under any name, that the addon didn't install. Enable with `installOperator=false` to use it, or remove it first |
| `namespaces-exist` | before | a namespace in `namespaces` that doesn't exist yet |
| `operators-ready` | after | waits until the CRDs are established, both operators have rolled out and taken their leader leases, and cert-manager has issued both webhooks' certificates and injected their CA; it names what's still missing, such as cert-manager not running |

Both webhooks fail closed: until `operators-ready` passes, no RabbitmqCluster can be made or changed.

### Parameters

| Parameter | Default | What it does |
| --- | --- | --- |
| `version` | `2.23.3` | The operator pair: cluster-operator 2.23.3 and messaging-topology-operator 1.20.6, for RabbitMQ 4.3 and 4.4 |
| `installOperator` | `true` | Install the operators. Off, the addon installs its definitions and admission policies alone |
| `namespaces` | `[rabbitmq]` | Where the operators run clusters and topology, or `["*"]` for everywhere |
| `replicas` | `1` | Replicas of each operator; one leads, the rest stand by |
| `monitoring` | `false` | A PodMonitor for cluster-operator, for the prometheus addon |
| `clusters` | the hub | The clusters the operators go on |
| `resources`, `nodeSelector`, `tolerations`, `affinity`, `priorityClassName` | upstream's | The operators' pods |
| `imageRegistry`, `imagePullSecrets` | | A mirror of `ghcr.io` for both operators |
| `crdsURL` | RabbitMQ's GitHub releases | Where the CRDs Job reads the release manifests |

## A cluster

A platform broker in `rabbitmq`, on RabbitMQ 4.4, three nodes for quorum queues, TLS from a cert-manager issuer, and
shared with the `orders` namespace:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: broker
  namespace: rabbitmq
spec:
  components:
    - name: events
      type: rabbitmq-operator/v1alpha1/cluster
      properties:
        version: "4.4"
        replicas: 3
        storage:
          size: 20Gi
        tls:
          issuer:
            name: platform-ca
        shareWith:
          - orders
```

`version` is required and pins the image (4.4 runs `rabbitmq:4.4.2-management`, 4.3 runs `rabbitmq:4.3.9-management`),
so an addon upgrade never moves a broker's RabbitMQ. Every feature flag is enabled as soon as the cluster runs, so
the next minor is always a safe step.

`replicas` must be odd, as quorum queues need a majority, unless `allowEvenReplicas` says you mean it. It only goes
up: RabbitMQ's operator refuses a scale down, and the addon's `rabbitmq-scale-safety` policy refuses it when it's
applied, with the reason, rather than leaving the cluster stuck mid-reconcile. Scaling to 0 and back is allowed.

The cluster's status says how many replicas are ready, why the operator can't reconcile it if it can't, and when it's
paused. Its details give its `host`, `amqpPort`, `managementPort`, whether it serves `tls`, its RabbitMQ `version`, and
`adminSecret`, the name of the Secret holding the default user. That user is an administrator: give apps a `user` of
their own.

### Isolation

The cluster's NetworkPolicy lets clients reach AMQP (5672 and 5671, and the stream ports with the `rabbitmq_stream`
plugin) from its own namespace and the namespaces `shareWith` lists; the HTTP API (15672 and 15671) from its own
namespace and `rabbitmq-system`, where the topology operator calls it; and clustering (4369, 25672 and 35672 to 35682)
from its own pods only. With `monitoring`, Prometheus reaches 15692 from `isolation.monitoringNamespace`. It needs a CNI
that enforces NetworkPolicies; `isolation.enabled: false` leaves it out.

### TLS

`tls.issuer` has cert-manager make the cluster's certificate, for its Service and each node, and checks clients'
certificates against the same CA. `tls.secret` names a Secret you made instead, holding `tls.crt` and `tls.key`, with
`caSecret` for the CA. `requireTLS` closes the plain listeners, so clients use 5671 and 15671.

## Queues, exchanges and users

A team's exchange, its queue bound to it, and the user its service connects as, in the team's own namespace on the
platform broker above:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: orders-messaging
  namespace: orders
spec:
  components:
    - name: orders
      type: rabbitmq-operator/v1alpha1/exchange
      properties:
        cluster:
          name: events
          namespace: rabbitmq
    - name: orders-created
      type: rabbitmq-operator/v1alpha1/queue
      properties:
        cluster:
          name: events
          namespace: rabbitmq
      traits:
        - type: rabbitmq-operator/v1alpha1/binding
          properties:
            bindings:
              - exchange: orders
                routingKey: order.created
    - name: orders-api
      type: rabbitmq-operator/v1alpha1/user
      properties:
        cluster:
          name: events
          namespace: rabbitmq
        permissions:
          - vhost: /
            read: ^orders
            write: ^orders
```

The `orders` namespace must be in the broker's `shareWith`, and in the addon's `namespaces`. Queues are quorum queues
and durable by default. Deleting a queue or vhost component leaves the queue, and its messages, on the broker, unless
its `deletionPolicy` is `delete`.

The topology operator generates `orders-api`'s password and writes the username and password to the Secret
`orders-api-user-credentials`, which the service reads by name; nothing in the Application carries it. To set a
password yourself, make a Secret with `username` and `password` keys, label it `rabbitmq.com/topology-operator=true`
(the topology operator refuses any other), and name it in `password.secret`. A user gets
the `administrator` tag only with `allowAdmin`.

## Deletion protection

Deleting a RabbitmqCluster deletes its volumes, and every message on them. Each cluster component is labelled
`rabbitmq.oam.dev/deletion-protection=true` until `deletionProtection` is turned off, and the addon's
`rabbitmq-deletion-protection` policy refuses deleting a cluster so labelled, whoever asks: an Application's garbage
collection, a `kubectl delete`, or a namespace going. To delete one, set `deletionProtection: false` and apply that on
its own, then delete it.

## Upgrades

### RabbitMQ

A cluster's RabbitMQ moves when its `version` does, one minor at a time: 4.3 to 4.4, never 4.3 to 4.5, and never back,
as an older RabbitMQ can't read what a newer one wrote. The addon's `rabbitmq-version-skew` policy refuses any other
move on the live object.

### The operators

Each operator upgrade restarts every RabbitMQ cluster once, as the operator rolls each StatefulSet to its new
template. The addon moves one operator minor at a time and never back.

### From 1.x

The 1.x addon installed Bitnami's chart through Flux, with RabbitMQ 3.10 by default, which these operators can't run.
[Upgrading from 1.x](/addons/catalog/rabbitmq-operator/upgrading) gives the whole move.

## Disabling

Disabling waits until every RabbitMQ cluster in the addon's namespaces is gone: the `rabbitmq-in-use` ConfigMap, which
goes first, can't be deleted while one exists, and nothing else goes meanwhile. KubeVela also refuses the disable while
an Application uses one of the addon's definitions. Once they're gone, the disable removes the operators, their
webhooks, certificates and RBAC, and the admission policies, and leaves the CRDs and the `rabbitmq` namespace.

Disable this addon before cert-manager: with cert-manager gone, both webhooks refuse every change.

## Already running a RabbitMQ operator?

The `existing-install` check refuses to install a second one. Enable with `installOperator=false` to use the one you
have: the addon then installs its definitions, and the admission policies, which cover the clusters its `cluster`
definition labels.
