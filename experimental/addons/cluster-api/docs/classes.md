---
title: ClusterClasses
---

A ClusterClass is the platform team's design for one kind of cluster on one infrastructure: the machine templates, the
control plane, and the variables a `cluster` component may set, with their schema. The addon installs none: a class is
specific to an infrastructure and to an organisation, and Cluster API checks each component's variables against it.

Put each class in the namespace its Clusters go in (`capi-clusters` by default), or in a namespace of its own that
Clusters reference with `classNamespace`.

## Where to start

Each provider publishes a class to start from, with the templates it refers to:

| Provider | Class |
| --- | --- |
| Docker (CAPD) | `quick-start`, in Cluster API's [`clusterclass-quick-start.yaml`](https://github.com/kubernetes-sigs/cluster-api/blob/v1.14.5/test/infrastructure/docker/templates/clusterclass-quick-start.yaml) |
| AWS (CAPA) | `cluster-template-simple-clusterclass.yaml` and its neighbours in CAPA's [templates](https://github.com/kubernetes-sigs/cluster-api-provider-aws/tree/main/templates) |
| Azure (CAPZ) | the [ClusterClass templates](https://capz.sigs.k8s.io/topics/clusterclass) in CAPZ's book |
| Google Cloud (CAPG) | `cluster-template-clusterclass.yaml` and its neighbours in CAPG's [templates](https://github.com/kubernetes-sigs/cluster-api-provider-gcp/tree/main/templates) |

## A development cluster with CAPD

With the Docker provider on (`infrastructure.docker=true`), apply CAPD's quick-start class into `capi-clusters`:

```shell
kubectl apply -n capi-clusters -f https://raw.githubusercontent.com/kubernetes-sigs/cluster-api/v1.14.5/test/infrastructure/docker/templates/clusterclass-quick-start.yaml
```

Its nodes need a CNI before they're ready. Give every registered cluster kindnet with a ClusterResourceSet of your own,
picking them by the label the `cluster` component puts on each Cluster it registers:

```yaml
apiVersion: addons.cluster.x-k8s.io/v1beta2
kind: ClusterResourceSet
metadata:
  name: kindnet
  namespace: capi-clusters
spec:
  clusterSelector:
    matchExpressions:
      - {key: cluster-api.oam.dev/register, operator: Exists}
  resources:
    - {kind: ConfigMap, name: kindnet}
  strategy: ApplyOnce
```

The `kindnet` ConfigMap holds Cluster API's [kindnet manifest](https://github.com/kubernetes-sigs/cluster-api/blob/v1.14.5/test/e2e/data/cni/kindnet/kindnet.yaml)
under one key, with `POD_SUBNET` set to the clusters' pod CIDR (`192.168.0.0/16` in the example on the definition's page).

The CAPD controller makes each node a container on the Docker it reaches through the socket. On a hub that is itself a
container, such as k3d, mount the host's socket into it and join it to the `kind` network, where CAPD puts the nodes:

```shell
k3d cluster create hub -v /var/run/docker.sock:/var/run/docker.sock@server:0
docker network create kind
docker network connect kind k3d-hub-server-0
```

Delete every Cluster before you delete the hub: the node containers are the host's, and outlive it otherwise.
