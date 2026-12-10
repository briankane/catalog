# MongoDB

Installs [MongoDB Controllers for Kubernetes](https://github.com/mongodb/mongodb-kubernetes), MongoDB's own operator,
and gives Applications the `mongodb/v1alpha1/replica-set` component: a replica set of their own, with users whose
passwords are read from Secrets. The [clickstack addon](../clickstack/) keeps HyperDX's data on it too. The chart
installs with the built-in `helmchart` component, or through Flux or Argo CD.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable mongodb
```

The [docs](docs/index.md) cover the component. This addon is separate from `mongodb-operator`, which runs
OT-Container-Kit's operator.
