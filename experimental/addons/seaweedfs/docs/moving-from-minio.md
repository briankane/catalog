---
title: Moving off MinIO
---

MinIO's community server and its operator are no longer maintained upstream: both repositories are archived, the last
community release is RELEASE.2025-10-15, and later security fixes ship only in the commercial AIStor. Its images are
no longer on Docker Hub, and quay.io refuses anonymous pulls, so a Tenant pod that is rescheduled may not be able to pull its image at all. The
`minio-operator` addon is deprecated for that reason. While the Tenant still runs, copy the data out.

This page moves a Tenant's buckets to SeaweedFS with the `seaweedfs/v1alpha1/mirror` step. The step copies to any
S3-compatible store, so the same steps move them to Ceph's object gateway (the
[rook-ceph addon](/addons/catalog/rook-ceph/)) or to a cloud provider's store: only the destination changes.

The move runs in five steps. Nothing is deleted from the Tenant until the last one.

Don't disable `minio-operator` until the move is done. Its chart keeps the Tenant CRD with the rest of its templates,
so the uninstall deletes the CRD, and with it every Tenant on the cluster. The Tenant's volume claims stay, but nothing
serves them any more.

## 1. Take stock of the buckets

You need a key on the Tenant that can list and read every bucket you want to move. Put it in a Secret in the
namespace the move will run in, under the keys `accessKey` and `secretKey`:

```shell
kubectl -n shop create secret generic minio-keys --from-literal=accessKey=<access key> --from-literal=secretKey=<secret key>
```

If the Tenant serves TLS with the operator's automatic certificate, that certificate is signed by the cluster's own
CA, which every namespace holds in the `kube-root-ca.crt` ConfigMap. Put it in a Secret, and name that in the step's
`source.ca`:

```shell
kubectl -n shop get configmap kube-root-ca.crt -o jsonpath='{.data.ca\.crt}' >ca.crt
kubectl -n shop create secret generic minio-ca --from-file=ca.crt
```

Then list the buckets and their sizes, with rclone or `mc`:

```shell
rclone lsd minio:
rclone size minio:<bucket>
```

## 2. Make the destinations

On SeaweedFS, give each bucket a `seaweedfs/v1alpha1/bucket` component, named for it, in the Application that will
use it. The operator makes the bucket and a key for it, which the mirror step and the clients both use. On another
store, make the buckets there, or let the step make each one with the name it had on MinIO.

## 3. Copy, while the Tenant is still in use

Add a `mirror` step after the deploy step. With `copy`, the default, it adds and updates objects and deletes nothing,
so the Tenant's clients can keep writing meanwhile:

```yaml
      - name: copy
        type: seaweedfs/v1alpha1/mirror
        properties:
          source:
            endpoint: https://minio.minio-tenant.svc
            buckets: ["photos"]
            credentials:
              secret: minio-keys
            ca:
              secret: minio-ca
          destination:
            seaweedfs:
              bucket: photos
```

The step waits for the copy, then checks it: every object on the Tenant must be at the destination, with the same
size and checksum. Its message says what it carried, such as `1 buckets, 1000 objects (52428800 bytes): 1000 copied,
verified, no differences`, and any difference fails the step, naming the first. A large bucket can take a while: the
Job runs for six hours by default, and `timeout` gives it longer. A run that stops part way can be run again (restart
the workflow), and copies only what isn't there yet. Any change to the Application restarts its workflow too, so
every mirror step in it runs again each time, copying only what changed.

To move every bucket to a store that makes them by name, leave `buckets` out (it means every bucket the key can
list) and name a store in `destination.s3`.

## 4. Move the clients

Point each client at the new endpoint and key. For a bucket component, its status gives both: the endpoint in its
details, and the Secret holding its key (`<component>-s3`, under `accessKey` and `secretKey`). Then stop anything
still writing to the Tenant.

## 5. Copy what changed, then retire the Tenant

Once nothing writes to the Tenant, run the step one last time with `mode: sync`, under a new step name so it runs:

```yaml
      - name: final-sync
        type: seaweedfs/v1alpha1/mirror
        properties:
          mode: sync
          source:
            endpoint: https://minio.minio-tenant.svc
            buckets: ["photos"]
            credentials:
              secret: minio-keys
            ca:
              secret: minio-ca
          destination:
            seaweedfs:
              bucket: photos
```

`sync` copies the last changes and also deletes destination objects that the Tenant no longer has, so the two match.
When it reports no differences, the Tenant's data is all at the destination.

Then:

1. Take the mirror steps out of the Application, and delete the `minio-keys` and `minio-ca` Secrets.
2. Delete the Tenant (`kubectl -n minio-tenant delete tenant <tenant>`), and its volume claims if the operator kept
   them.
3. Disable the `minio-operator` addon once no Tenant is left: its uninstall deletes the Tenant CRD.

## What it doesn't move

The step copies objects and their content type and modification time. It doesn't copy bucket policies, versioning
and object lock settings, lifecycle rules, or IAM users and their policies: set those on the new bucket components
(`versioning`, `objectLock`, `access`) or on the new store. Only an object's latest version is copied.
