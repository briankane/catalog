---
title: Moving from spark-kubernetes-operator
---

The older experimental `spark-kubernetes-operator` addon installs the GoogleCloudPlatform Spark operator 1.1.26
(`v1beta2-1.3.8-3.1.1`) through the fluxcd addon, with a `spark-workload` component. That operator became the Kubeflow
Spark Operator this addon installs, and the 1.x line is out of support. Its chart repository is gone too, so the old
addon can't be enabled on a new cluster: moving is also the fix.

The two addons have different names, so `vela addon upgrade` never takes one to the other. You disable the old one and
enable this one, in that order: this addon refuses to install while the old operator runs, as two operators would
submit every SparkApplication twice. Both use the same `sparkoperator.k8s.io/v1beta2` API, so your SparkApplications
carry across.

## What it costs

- **Disabling the old addon deletes its `spark-cluster` namespace**, which it created, and every SparkApplication and
  pod in it. A run is history rather than data, but keep a copy first if you want one:

  ```shell
  kubectl get sparkapplications -n spark-cluster -o yaml > spark-cluster-runs.yaml
  ```

- Applications using `spark-workload` stop rendering once it goes, until they move to `spark/v1alpha1/application`.
- The old `spark-workload` bound the cluster's `edit` role to the namespace's `default` service account for every
  application. Nothing here grants anything cluster-wide: the driver runs as the namespace's `spark` service account,
  with a Role in that namespace only.

## The order to move in

1. Let runs in flight finish, and copy what you want to keep from `spark-cluster`.
2. Disable the old addon. Flux uninstalls the 1.1.26 release; its CRDs stay.

   ```shell
   vela addon disable spark-kubernetes-operator
   ```

3. Enable this one. Its check passes once the old controller is gone, and its Job upgrades the CRDs in place.

   ```shell
   vela addon enable spark-operator
   ```

4. Add a `spark/v1alpha1/service-account` component to each namespace that runs Spark.
5. Move each `spark-workload` component to `spark/v1alpha1/application`, as below.

SparkApplications in other namespaces are picked up by the new operator as they are.

## Mapping the parameters

| spark-kubernetes-operator | spark-operator |
| --- | --- |
| `clusters` | `clusters`, the same |
| `namespace` (`spark-operator`) | `namespace`, the same default |
| `createWebhook` | gone: the webhook always runs on the 2.x operator |
| `imageRepository`, `imageTag` | `imageRegistry` (the image's path is now `kubeflow/spark-operator/controller`) and `version` |
| `createSparkServiceAccount` | a `spark/v1alpha1/service-account` component in each namespace that runs Spark |

## Mapping a component

A `spark-workload` component like this:

```yaml
    - name: my-spark-app
      type: spark-workload
      properties:
        name: my-spark-app
        namespace: spark-cluster
        type: Scala
        mode: cluster
        image: gcr.io/spark-operator/spark:v3.1.1
        imagePullPolicy: Always
        mainClass: org.apache.spark.examples.SparkPi
        mainApplicationFile: local:///opt/spark/examples/jars/spark-examples_2.12-3.1.1.jar
        sparkVersion: 3.1.1
        driver:
          cores: 1
        executor:
          cores: 1
          instances: 2
```

is this, in the Application's own namespace:

```yaml
    - name: my-spark-app
      type: spark/v1alpha1/application
      properties:
        type: Scala
        mainClass: org.apache.spark.examples.SparkPi
        mainApplicationFile: local:///opt/spark/examples/jars/spark-examples.jar
        driver:
          cores: 1
        executor:
          cores: 1
          instances: 2
```

- `name` and `namespace` are the component's name and the Application's namespace.
- `mode` is always `cluster`; the operator has deprecated `client`.
- `image` and `sparkVersion` default to Spark 4.2.1, the operator's own. An application built for Spark 3 keeps its
  image and says so with `sparkVersion`.
- `driver` and `executor` keep `cores`, `coreLimit`, `memory`, `labels` and `instances`; their `volumeMounts` move onto
  each volume, as `mountPath` and `mountOn`.
- `volumes` take a Secret, a ConfigMap, a PersistentVolumeClaim, a new claim the component makes, or an empty
  directory; `hostPath` is gone.
- `restartPolicy`, `arguments`, `sparkConf`, `hadoopConf`, `sparkConfigMap`, `hadoopConfigMap`, `deps` and `proxyUser`
  carry across as they are, but for `sparkConf` keys the operator sets itself.
