---
title: Thanos
---

The thanos addon installs [Thanos](https://thanos.io) on the hub, from the community's
[thanos chart](https://github.com/thanos-community/helm-charts), so the Prometheus on every cluster can be queried as
one. Thanos Query on the hub answers PromQL across all of them, Thanos Receive takes each cluster's samples live by
remote write, and an object store bucket keeps months of history, compacted and downsampled. Grafana gets it as a data
source, and an app on the hub gets its URL from the addon's source.

The addon pairs with the [prometheus addon](/addons/catalog/prometheus/guide), which runs a Prometheus on every
cluster and, with its `thanos` group on, sends to Thanos. Both are needed for anything beyond one cluster: Thanos has
no Prometheus of its own.

The addon's source is the `v1alpha1` API line of the `thanos` crate, so an Application names it in full, as
`thanos/v1alpha1/endpoint`; the installed definition is `thanos-v1alpha1-endpoint`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named, and the
[endpoint page](/addons/catalog/thanos/definitions/thanos-v1alpha1-endpoint) for its fields.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable thanos
```

On its own, this installs the thanos chart `0.55.0` from `https://thanos-community.github.io/helm-charts` into
`monitoring` on the hub, and runs Thanos Query over the hub's own Prometheus, through the sidecar the prometheus
addon runs with `thanos` on. That's live data and nothing kept: the rest of this page adds the bucket, then the other
clusters.

```shell
vela status addon-thanos -n vela-system
kubectl -n monitoring port-forward svc/thanos-query 9090
```

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `chartInstall=false` installs the source alone,
for a hub that runs Thanos some other way.

`version` takes an exact chart version, `0.55.0` or later, or a range within one minor, such as `~0.55.0`. A range
upgrades Thanos whenever a newer chart in it is published, hence the exact default. The chart is young and its minors
can break: 0.55.0 changed every selector, which a Deployment or StatefulSet can't change in place, so the addon starts
there. Going back to an older chart is refused.

## The cluster label

Every Prometheus the prometheus addon runs carries the name of its cluster as the `cluster` external label: `local` on
the hub, and the name each spoke was joined with. A workflow step writes the name into the `prometheus-cluster`
ConfigMap on each cluster once Prometheus is deployed there, and Prometheus reads it from there. Thanos needs it. In a bucket, two clusters' blocks with
the same labels look like one Prometheus overlapping itself, and the Compactor stops; in Receive, their series
collide. With it, `count by (cluster) (up)` gives one row per cluster.

## Keeping history in a bucket

`objectStorage` adds the Store Gateway, which serves the bucket's blocks to Query, and the Compactor, which compacts,
downsamples and expires them. It takes an S3 or S3-compatible bucket, such as one from the
[seaweedfs addon](/addons/catalog/seaweedfs/guide), MinIO or AWS S3:

```shell
vela addon enable thanos \
  objectStorage.s3.endpoint=http://shared-s3.storage:8333 \
  objectStorage.s3.bucket=metrics objectStorage.s3.secretRef.name=metrics-s3
```

The access key stays in the Secret it names, in the addon's namespace, read into each Thanos pod's environment; it
never passes through the addon, so it's in no Application or record KubeVela keeps. A seaweedfs bucket writes that
Secret itself, with `accessKey` and `secretKey`. For any other store, make it ahead:

```shell
kubectl -n monitoring create secret generic metrics-s3 \
  --from-literal=accessKey=AKIA... --from-literal=secretKey=...
```

Leave `secretRef` out to use the pods' own cloud identity, such as IAM roles for service accounts on EKS, annotated
through `values.global.serviceAccount.annotations`. For GCS, Azure or anything else Thanos reads,
`objectStorage.secret` names a Secret holding a whole [Thanos objstore config](https://thanos.io/tip/thanos/storage.md/)
instead.

There is one Compactor per bucket: two on one bucket corrupt it. So with `objectStorage` the addon runs on one cluster
only, the hub by default, and refuses more. `retention` sets how long each resolution stays: raw samples for 30 days,
five-minute downsampling for 90 and one-hour for a year, by default.

## Every cluster's data

There are two ways for the other clusters' metrics to reach the hub, set on the prometheus addon, which takes one
value for every cluster it runs on:

| prometheus addon | What runs on each cluster | On the hub |
| --- | --- | --- |
| `thanos.receive` | Prometheus sends every sample to Receive by remote write | live, as it is scraped |
| `thanos.objectStorage` | A sidecar uploads each two-hour block to the bucket | 2 to 3 hours late, unless Query can reach the sidecar (`endpoints`) |

Receive is the usual choice for a fleet: each cluster needs only Receive's address and a certificate, not the bucket
or its key, and its data is on the hub at once. Don't set both: every sample would land in the bucket twice, which the
prometheus addon refuses. To move from one to the other, disable the prometheus addon and enable it again with the
new one: an upgrade keeps the parameters already set, so it would have both.

### Receive

`receive` runs Thanos Receive on the hub, beside Query. It keeps the last day on its volume and uploads two-hour
blocks to the bucket, so it needs `objectStorage`.

The other clusters reach it on its remote-write port, `10908`. Nothing stops anyone who can reach that port writing any
series, so outside the hub Receive takes only clients with a certificate signed by its CA: `receive.service` other
than `ClusterIP` needs `receive.tls`. Receive checks the certificate itself, so give it a `LoadBalancer` or `NodePort`
Service, which carries TLS through to it. A Gateway or Ingress that ends TLS would drop the client certificate, so it
isn't offered; `values.receive.ingress` and `values.receive.httpRoute` are there if you put your own auth in front.

The certificates are Secrets, by name, on each cluster: no key ever passes through an Application. A CA, kept off the
clusters, signs Receive's certificate and one for each cluster:

```shell
openssl req -x509 -newkey rsa:4096 -nodes -days 3650 -subj "/CN=thanos-receive-ca" -keyout ca.key -out ca.crt

openssl req -newkey rsa:2048 -nodes -subj "/CN=thanos-receive" -keyout receive.key -out receive.csr \
  -addext "subjectAltName=DNS:thanos-receive.example.com"
openssl x509 -req -in receive.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 365 -copy_extensions copy -out receive.crt
kubectl -n monitoring create secret generic thanos-receive-tls --type=kubernetes.io/tls \
  --from-file=tls.crt=receive.crt --from-file=tls.key=receive.key --from-file=ca.crt=ca.crt

openssl req -newkey rsa:2048 -nodes -subj "/CN=eu-west" -keyout eu-west.key -out eu-west.csr
openssl x509 -req -in eu-west.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 365 -out eu-west.crt
kubectl --context eu-west -n monitoring create secret generic thanos-receive-client --type=kubernetes.io/tls \
  --from-file=tls.crt=eu-west.crt --from-file=tls.key=eu-west.key --from-file=ca.crt=ca.crt
```

Make a client Secret the same way on every cluster that sends, the hub included. cert-manager can issue the same
Secrets from a CA issuer, which also renews them; a client certificate that lapses stops that cluster's samples.

Then Receive, and the prometheus addon pointed at it, where `thanos-receive.example.com` resolves to Receive's
LoadBalancer address:

```shell
vela addon enable thanos \
  objectStorage.s3.endpoint=http://shared-s3.storage:8333 \
  objectStorage.s3.bucket=metrics objectStorage.s3.secretRef.name=metrics-s3 \
  receive.service=LoadBalancer receive.tls.secret=thanos-receive-tls
vela addon enable prometheus \
  thanos.receive.url=https://thanos-receive.example.com:10908/api/v1/receive \
  thanos.receive.tls.secret=thanos-receive-client
```

Where the address is an IP, as a NodePort's is, put it on Receive's certificate (`IP:` in `subjectAltName`), or give
the name that is on it in `thanos.receive.tls.serverName`.

`receive.replicas` spreads the samples over more Receive pods, and `receive.replicationFactor` keeps each on that many
of them. A write succeeds once a majority have it, so 3 and 3 keep every cluster writing while one pod is down. Both
default to 1, which fits a trial; Query dedupes the copies by their `receive_replica` label.

### Sidecars and the bucket

With `thanos.objectStorage` on the prometheus addon, each cluster's sidecar uploads to the same bucket, so each
needs the bucket's Secret in its own `monitoring` namespace, made by hand, by external-secrets or from Git, never by a
definition, which would put the key in KubeVela's records. The hub's Store Gateway serves what's uploaded, two to three
hours after it's scraped. `hubPrometheus`, on by default, has Query read the hub's own sidecar for its last two hours;
`endpoints` adds other Store APIs the hub can route to, such as a spoke's sidecar, for theirs. The Store API is plain
gRPC unless TLS is set up through `values`, so only list what's on a network you trust.

## Querying

With the [grafana addon](/addons/catalog/grafana/guide) enabled, in either order, Grafana lists a Thanos data source
(uid `thanos`) beside the Prometheus one, which stays the default, so dashboards built on the hub's Prometheus keep
working. `grafanaDatasource=false` leaves it out.

```promql
count by (cluster) (up)
```

An app on the hub gets Query's URL from the `thanos/v1alpha1/endpoint` source, which stops the Application before it
deploys if the addon isn't there:

```yaml
  sources:
    - name: thanos
      type: thanos/v1alpha1/endpoint
```

`queryFrontend` puts Query Frontend in front, which splits long range queries and caches their results; Grafana's data
source still points at Query. HA Prometheus pairs (`replicas=2` on the prometheus addon) are deduped by their
`prometheus_replica` label with nothing to set.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later;
`installWith=argo` writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. The addon enables either
when it's missing, and waits until Flux or Argo CD has the chart running before it reports healthy. Already running
Thanos from this chart? [Already running thanos?](/addons/catalog/thanos/already-running) has what the addon does with
it.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/thanos/parameters) page. For a chart
setting with no parameter, the hidden `values` parameter passes
[chart values](https://github.com/thanos-community/helm-charts/blob/thanos-0.55.0/charts/thanos/values.yaml) as they
are, such as `query.extraArgs` or a component's own `resources`. They override what the parameters set. The chart checks
its values against its schema, so a misspelt key fails the install rather than being ignored.

`monitoring` adds ServiceMonitors for every component and the chart's alerting rules, for the prometheus addon's
Prometheus; both need its CRDs, so it's off by default.

## Beside the older addon

The catalog's `prometheus-server` addon has a `thanos` switch of its own, which runs a 2019 Thanos Query that reaches
every cluster's Prometheus by its Service IP, with no bucket. It only works on a flat network. It's left as it is. To
move, enable the prometheus addon with `thanos` on and this addon, then disable `prometheus-server` once nothing reads
it.

## Disabling

```shell
vela addon disable thanos
```

Disabling uninstalls Query, Receive, the Store Gateway and the Compactor. It leaves:

- The bucket and every block in it, which is the point of it. A later install over the same bucket picks the history
  up again.
- The volumes of Receive, the Store Gateway and the Compactor, which Kubernetes keeps when a StatefulSet goes. Receive's
  holds what it hadn't uploaded yet. To let them go:

  ```shell
  kubectl -n monitoring delete pvc -l app.kubernetes.io/name=thanos
  ```

- The Secrets you made: the bucket's key and Receive's certificates, on each cluster.

Disabling the prometheus addon leaves each cluster's `prometheus-cluster` ConfigMap, which holds only the cluster's
name; a later enable writes it again.
