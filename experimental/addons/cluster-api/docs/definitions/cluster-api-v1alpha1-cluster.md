---
title: cluster
---

## Keep a cluster when its component goes

Removing a `cluster` component, or deleting its Application, deletes the Cluster, and Cluster API then deletes its
machines. For a cluster you can't lose, give the Application a `garbage-collect` rule that keeps the Cluster:

```yaml
  policies:
    - name: keep-the-cluster
      type: garbage-collect
      properties:
        rules:
          - selector:
              componentTypes: [cluster-api-v1alpha1-cluster]
              resourceTypes: [Cluster]
            strategy: never
```

The selector names the definition as KubeVela records it, `cluster-api-v1alpha1-cluster`, not as a component's `type`
writes it: a rule naming `cluster-api/v1alpha1/cluster` matches nothing, and the Cluster goes with its component.

Select the `Cluster` alone, by `resourceTypes`. A rule that keeps every object the component makes stops KubeVela from
applying changes to it, such as a new node pool size, because KubeVela 1.12 skips a healthy component whose objects all
sit in its root ResourceTracker. With the rule, the Cluster and its machines stay when the component goes, and the
registration goes with it: the cluster drops out of `vela cluster list`, and Applications can't deploy into it until a
component registers it again.

## Examples

A development cluster from CAPD's quick-start class, with one node pool, registered as `dev`:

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
        network:
          pods: ["192.168.0.0/16"]
          services: ["10.128.0.0/12"]
          serviceDomain: cluster.local
        workers:
          - name: md-0
            class: default-worker
            replicas: 1
        variables:
          imageRepository: ""
        cluster:
          labels:
            env: dev
          alias: Dev (CAPD)
```

A production cluster on AWS from a class the platform team keeps in `capi-classes`, with three control plane machines,
a node pool the cluster autoscaler sizes, and the Cluster kept if the component goes:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: cluster-prod-eu
  namespace: vela-system
spec:
  components:
    - name: prod-eu
      type: cluster-api/v1alpha1/cluster
      properties:
        class: aws-standard
        classNamespace: capi-classes
        kubernetesVersion: v1.34.2
        controlPlane:
          replicas: 3
        workers:
          - name: general
            class: default-worker
            autoscaling:
              min: 3
              max: 12
        variables:
          region: eu-west-1
          sshKeyName: platform
        cluster:
          labels:
            env: prod
            region: eu-west-1
  policies:
    - name: keep-the-cluster
      type: garbage-collect
      properties:
        rules:
          - selector:
              componentTypes: [cluster-api-v1alpha1-cluster]
              resourceTypes: [Cluster]
            strategy: never
```

## Deploying into the clusters

Once registered, a cluster is picked like any other. An Application deploying into every development cluster, by label:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: hello
  namespace: default
spec:
  components:
    - name: hello
      type: webservice
      properties:
        image: nginx:1.27-alpine
  policies:
    - name: everywhere
      type: topology
      properties:
        clusterLabelSelector:
          env: dev
```

## Status

The component is healthy once Cluster API reports the Cluster `Available` and, with `register` on, the cluster is
registered. The message gives the machine counts while it provisions, what Cluster API can't do with the class or its
variables, and where to look while registration waits:

| Message | Means |
| --- | --- |
| `Provisioning: control plane 0 of 1 ready, workers 0 of 2` | Cluster API is making the machines |
| `Provisioning: ClusterClass quick-start not found` | the class, or a variable, is wrong: Cluster API says what |
| `Waiting for registration: see kubectl -n capi-clusters logs deploy/dev-kubevela-register` | the cluster is up, and the pod registering it says why it hasn't yet |
| `Ready, registered as dev: control plane 1 of 1 ready, workers 1 of 1` | done |
| `Paused: Cluster API leaves it as it is until paused is off` | `paused` is on |
| `Deleting: Cluster API is removing its machines` | the Cluster is being deleted |

The details give the phase, the class, the Kubernetes version, the machine counts, the API server's endpoint and
whether the cluster is registered. They never hold a credential.
