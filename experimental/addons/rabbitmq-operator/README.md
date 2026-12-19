# RabbitMQ (experimental)

Installs RabbitMQ's own [cluster-operator](https://github.com/rabbitmq/cluster-operator) and
[messaging-topology-operator](https://github.com/rabbitmq/messaging-topology-operator), which run
[RabbitMQ](https://www.rabbitmq.com/) clusters on Kubernetes and the vhosts, queues, exchanges, users and shovels in
them. The operators go on the hub, or on the clusters `clusters` names, and act only in the namespaces `namespaces`
lists. Both take their webhook certificates from cert-manager, so enable the cert-manager addon first.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm \
  --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable cert-manager
vela addon enable rabbitmq-operator                                 # cluster-operator 2.23.3, topology 1.20.6, namespace rabbitmq
vela addon enable rabbitmq-operator namespaces='{orders,payments}'  # clusters in namespaces of your own
vela addon enable rabbitmq-operator installOperator=false           # the definitions and policies alone
```

| Definition | Type | What it is |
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

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. Clusters are protected from deletion until
`deletionProtection` is turned off, and disabling waits until every RabbitMQ cluster is gone. Upgrading from 1.x,
which ran Bitnami's chart through Flux, needs `migration.enabled=true`: see `docs/upgrading.md`.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/rabbitmq-operator/guide.
