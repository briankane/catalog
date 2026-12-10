# SeaweedFS

Installs the [SeaweedFS operator](https://github.com/seaweedfs/seaweedfs-operator) and gives Applications
S3-compatible storage of their own through the `seaweedfs/v1alpha1` crate: a store (`cluster`), buckets with their own
keys (`bucket`), users, IAM policies and roles, CSI volumes, scheduled admin scripts, and backup and restore steps. A
store can be shared with other namespaces. The chart installs with the built-in `helmchart` component, or through Flux
or Argo CD.

It's in the catalog's experimental registry, which the first line adds. It needs KubeVela 1.12 or later and Kubernetes
1.30 or later.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable seaweedfs
```

The [docs](docs/index.md) cover the components.
