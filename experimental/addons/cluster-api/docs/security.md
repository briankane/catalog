---
title: Security
---

Cluster API holds the keys to every cluster it makes, and this addon gives KubeVela the run of each one it registers.
This page says what sits on the hub because of each, and what a cluster's owner can do about it.

## What Cluster API puts on the hub

Cluster API is a set of controllers on the hub with broad access there: the operator's ClusterRole is everything on
everything, and each provider's controllers make and delete whatever a Cluster owns. Anyone who can change their
Deployments, or read Secrets in a Cluster's namespace, holds what they hold. Run Cluster API on a hub only the platform
team administers.

For each cluster, Cluster API writes `<cluster>-kubeconfig` beside the Cluster on the hub: a client certificate in
`system:masters` for a kubeadm control plane, renewed by Cluster API. Whoever can read it is admin on that cluster, and
nothing on the cluster can revoke it short of rotating its CA. Keep `get` on Secrets in the Clusters' namespaces to the
platform team, and give each team a namespace of its own for its Clusters, with the `namespace` parameter, rather than
one shared one.

A cloud provider's settings Secret in `vela-system` holds what its controller starts with. Prefer workload identity,
so that Secret holds no long-lived key.

## What registering adds

| On | What | Lasts |
| --- | --- | --- |
| The workload cluster | ServiceAccount `kube-system/kubevela`, bound to `cluster-admin` | until the cluster's owner deletes it |
| The hub, the Clusters' namespace | one pod per cluster, which may `get` that cluster's `<cluster>-kubeconfig` and nothing else | as long as the component |
| The hub, `vela-system` | the cluster's Secret: the API server's endpoint, its CA, and a token for `kube-system/kubevela` | the token, `tokenTTL` (an hour by default) |

The pod holds the kubeconfig in memory only: its file system is read-only, and its one writable directory is in memory.
It never writes the kubeconfig anywhere, never logs a credential, and may patch only its own cluster's Secret in
`vela-system`: it can't create one, or touch another's. A compromised pod gets one cluster's admin kubeconfig, which
Cluster API's own controllers on the hub already hold.

The token is what KubeVela reaches the cluster with. A copy taken from the hub works until it expires, and the pod mints
the next one when four fifths of the last one's life have passed. A shorter `tokenTTL` shortens that window, down to ten
minutes.

Nothing KubeVela renders holds a credential. The cluster's Secret is rendered with a name, labels and annotations only,
so the ResourceTrackers and revisions KubeVela keeps hold none either, and the component's status reads only the Secret's
labels and annotations.

## KubeVela is cluster-admin

KubeVela gets `cluster-admin` on every cluster it registers, as it has for a cluster joined with `vela cluster join`.
Anyone who can deploy an Application into a registered cluster can do anything there that their Application asks for,
within what KubeVela's own checks allow. Limit who may deploy where with KubeVela's projects and definition
restrictions on the hub.

## Taking access away

A cluster's owner takes KubeVela's access away by deleting what the ClusterResourceSet made:

```shell
kubectl delete clusterrolebinding kubevela
kubectl -n kube-system delete serviceaccount kubevela
```

The token in use stops working at once, as its ServiceAccount is gone, and the pod can't mint another. The
ClusterResourceSet applies once only, so nothing on the hub puts them back. To give access back, apply them again by
hand; the pod registers the cluster within a minute.

Setting `register: false` on the component removes the registration on the hub (the pod, its access, and the cluster's
Secret) but leaves the ServiceAccount and its binding on the cluster: delete them as above.
