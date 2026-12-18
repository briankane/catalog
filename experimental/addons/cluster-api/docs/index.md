---
title: Cluster API
---

The cluster-api addon installs [Cluster API](https://cluster-api.sigs.k8s.io) on the hub, through its operator, and gives
Applications a `cluster` component that makes a Kubernetes cluster from a ClusterClass and registers it with KubeVela.
Once it's registered, any Application can deploy into it by name or by label, the same as a cluster joined by hand.

Removing a `cluster` component deletes the cluster and its machines. For one you can't lose, keep the Cluster with a
`garbage-collect` rule, as [the definition's page](/addons/catalog/cluster-api/definitions/cluster-api-v1alpha1-cluster#keep-a-cluster-when-its-component-goes)
shows, before anything else.

## Install

The addon is in the catalog's experimental registry, which the first command adds. It needs the cert-manager addon,
whose certificates serve the operator's and every provider's webhooks, and installs it first if it isn't there.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable cluster-api
```

That installs the operator (chart 0.30.1, in `capi-operator-system`), Cluster API v1.14.5 with the kubeadm bootstrap and
control plane providers, and the `cluster-api/v1alpha1/cluster` definition. It makes the `capi-clusters` namespace for
Clusters, and never deletes it. It needs KubeVela 1.12 or later and Kubernetes 1.33 or later on the hub.

Turn on the infrastructure each cluster runs on, with its credentials in a Secret in `vela-system` that the operator
reads when it installs the provider:

```shell
kubectl -n vela-system create secret generic capa-credentials \
  --from-literal=AWS_B64ENCODED_CREDENTIALS="$(clusterawsadm bootstrap credentials encode-as-profile)"
vela addon enable cluster-api infrastructure.aws.enabled=true infrastructure.aws.configSecret=capa-credentials
```

| Provider | Parameter | Runs in |
| --- | --- | --- |
| Docker (CAPD), for development only | `infrastructure.docker=true` | `capd-system` |
| AWS (CAPA) | `infrastructure.aws.enabled=true`, `infrastructure.aws.configSecret` | `capa-system` |
| Azure (CAPZ), with Azure Service Operator | `infrastructure.azure.enabled=true` | `capz-system` |
| Google Cloud (CAPG) | `infrastructure.gcp.enabled=true`, `infrastructure.gcp.configSecret` | `capg-system` |
| k3s bootstrap and control plane | `bootstrap.k3s.enabled=true` | `capi-k3s-bootstrap-system`, `capi-k3s-control-plane-system` |
| Anything else clusterctl knows, such as vSphere or Metal3 | `extraProviders` | `<name>-system` |

Credentials are never parameters. Where a provider offers workload identity (IRSA on AWS, workload identity on Azure and
Google Cloud), prefer it, and leave the settings Secret out or hold only what the provider needs to start.

Switching a provider off leaves it running, as the addon keeps every provider it installed: one removed under
Clusters that still use it would strand their machines. Once no Cluster uses it, remove it by deleting its provider,
and the operator uninstalls its controllers:

```shell
kubectl -n capa-system delete infrastructureprovider aws
```

The Docker provider makes each node a container on the hub's Docker, and its controller mounts the Docker socket, so
it is root on the node it runs on. It's for a laptop or a throwaway test cluster, never a shared one.

The operator fetches each provider's components from GitHub. Where the hub can't reach GitHub, point it at a mirror per
provider with `providerMirrors`; where many hubs share one address, give it a token with `githubTokenSecret`, as GitHub
lets an unauthenticated address fetch 60 times an hour.

## Make a cluster

A cluster comes from a ClusterClass: the platform team's design for one kind of cluster on one infrastructure, with
the machines, the control plane and the variables people may set. [Classes](/addons/catalog/cluster-api/classes) says where to find one for
each provider. With a class in `capi-clusters`, the cluster is a component of an Application in `vela-system`:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: cluster-dev
  namespace: vela-system
spec:
  components:
    - name: dev
      type: cluster-api/v1alpha1/cluster
      properties:
        class: quick-start
        kubernetesVersion: v1.34.0
        workers:
          - name: md-0
            class: default-worker
            replicas: 1
```

Cluster API makes the machines, and the component reports their counts as it goes. Once the cluster is available,
KubeVela registers it as `dev` (the component's name, or `cluster.name`), and `vela cluster list` shows it:

```shell
vela cluster list
```

Then any Application deploys into it:

```yaml
  policies:
    - name: to-dev
      type: topology
      properties:
        clusters: ["dev"]
```

The component's form in VelaUX has three tabs: General (the class, the version, the control plane, the variables),
Node Pools, and Cluster (the name, labels and alias it's registered under). [The definition's
page](/addons/catalog/cluster-api/definitions/cluster-api-v1alpha1-cluster) has more examples, and what each status message means.

## How registration works

Cluster API keeps an admin kubeconfig for each cluster it makes, in `<cluster>-kubeconfig` beside the Cluster on the hub.
The addon never copies it. Instead the component adds, for each cluster:

1. A ServiceAccount `kube-system/kubevela` on the workload cluster, bound to `cluster-admin`, which Cluster API applies
   once with a ClusterResourceSet in `ApplyOnce` mode. Once means once: if the cluster's owner deletes the binding,
   nothing puts it back.
2. One small pod on the hub, `<component>-kubevela-register` in the Cluster's namespace, which may read that cluster's
   `<cluster>-kubeconfig` alone and patch that cluster's Secret in `vela-system` alone. It reads the kubeconfig into
   memory, mints a token for `kube-system/kubevela` lasting `tokenTTL` (an hour by default), and writes the token, the
   CA and the endpoint into the cluster's Secret. It mints the next one when four fifths of the last one's life have
   passed.
3. The cluster's Secret in `vela-system`, which KubeVela renders with a name and labels and nothing else: the pod adds
   the credentials, so they never appear in anything KubeVela renders or records, its ResourceTrackers and revisions
   among them.

A token taken from the hub stops working within the hour. [Security](/addons/catalog/cluster-api/security) says what that does and doesn't
protect against.

Registering writes into `vela-system`, so the component refuses to register from an Application anywhere else, or a
Cluster made on a managed cluster rather than the hub. Set `register: false` to make a Cluster without registering it.

## Node pools

Each entry in `workers` is a MachineDeployment from one of the class's worker classes, matched by its `name`, so
editing an entry changes that pool and no other. Scale one by changing its `replicas`.

To let the [cluster autoscaler](https://github.com/kubernetes/autoscaler/tree/master/cluster-autoscaler/cloudprovider/clusterapi) size a
pool, give it `autoscaling` in place of `replicas`. The pool then carries the autoscaler's bounds, and KubeVela leaves its
size alone: the component refuses `replicas` beside `autoscaling`, so the two can't fight. The autoscaler itself is
yours to run, pointed at the hub.

## Upgrades

`capiVersion` moves the core, kubeadm and Docker providers. Cluster API supports upgrades one minor at a time and no
downgrade, so the addon refuses a skipped minor and any downgrade, patch downgrades included. This version of the addon
runs the v1.14 line, and refuses any other.

Cluster API 1.16 stops serving its `v1beta1` API. Before moving to it, check that every provider you run declares the
`v1beta2` contract: when this addon was released, the AWS, Azure, Google Cloud and k3s providers didn't. The addon
version that brings 1.16 asks you to acknowledge that before it crosses.

The cloud and k3s providers move on their own `version`. Each workload cluster's Kubernetes moves with its component's
`kubernetesVersion`, one minor at a time.

## Disabling the addon

By default, disabling leaves the providers, their controllers and their namespaces, and the `capi-clusters` namespace,
so any Cluster still there keeps its controllers and its machines are never stranded. The operator goes, as it only
installs the providers. Delete every Cluster before you disable the addon if you want them gone: on a cloud, a Cluster
whose provider has gone keeps its machines running, and billing.

With `removeProvidersOnDisable=true`, the providers go too, before the operator, and any Cluster left has no controller:
its finalizers never clear. The CRDs stay either way.

A `cluster` component belongs to its own Application, not to the addon, so disabling the addon leaves it alone.

## Already running Cluster API?

The addon refuses to install where Cluster API already runs and the addon didn't put it there, installed by `clusterctl
init` or by another copy of the operator, as two would fight over the same providers and Clusters. Enable it with
`chartInstall=false` to install only the `cluster` definition on top of what's there, or remove the other install
first. [Already running](/addons/catalog/cluster-api/already-running) covers an operator chart installed with Helm.
