# kubescape

Installs the [Kubescape](https://kubescape.io/) operator from the `kubescape-operator` chart `1.43.0`, which scans the
cluster against security frameworks, scans each workload's images for known vulnerabilities, and learns what each
container loads through a node agent. The results stay in the cluster, in each workload's namespace. The addon's
`kubescape/v1alpha1` definitions work with them: `exception` accepts findings for an Application's own workloads, and
`findings` gives another component's scans to a component that waits on them.

It needs KubeVela 1.12 or later and Kubernetes 1.33 or later.

## Install

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kubescape
```

It installs on the hub alone by default. Nothing is sent anywhere unless `backend.server` is set, its credentials a
`kubescape-backend` Config that the addon copies without reading.

## Disable

```shell
vela addon disable kubescape
```

Refused while a ClusterSecurityException exists. The results go with the `kubescape` namespace; the CRDs are left
behind. See the [guide](https://kubevela.io/addons/catalog/kubescape/guide) for the details.
