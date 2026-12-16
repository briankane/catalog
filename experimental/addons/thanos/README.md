# Thanos (experimental)

Installs [Thanos](https://thanos.io) on the hub from the community's thanos chart: Query over every cluster's
Prometheus, Receive taking their samples live by remote write, and a Store Gateway and Compactor over an object store
bucket that keeps months of history. It pairs with the prometheus addon, whose `thanos` group sends each cluster's
data to it, and whose `cluster` external label tells the clusters apart.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable thanos                     # Query alone, over the hub's Prometheus sidecar
vela addon enable thanos \
  objectStorage.s3.endpoint=http://shared-s3.storage:8333 \
  objectStorage.s3.bucket=metrics objectStorage.s3.secretRef.name=metrics-s3 \
  receive.service=LoadBalancer receive.tls.secret=thanos-receive-tls
```

| Definition | Type | What it is |
| --- | --- | --- |
| `thanos/v1alpha1/endpoint` | Source | Thanos Query's in-cluster URL on the hub, read from its Service |

Credentials are Secrets, by name: the bucket's key in the addon's namespace, and Receive's server and client
certificates on each cluster. None passes through an Application. With a bucket there is one Compactor per bucket, so
the addon runs on one cluster, the hub.

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `version` is a chart version from 0.55.0, or a range within
one minor. Disabling leaves the bucket's blocks and the components' volumes.

The guide is `docs/index.md`, published at https://kubevela.io/addons/catalog/thanos/guide.
