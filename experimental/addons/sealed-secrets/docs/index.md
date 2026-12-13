---
title: Sealed Secrets
---

The sealed-secrets addon installs Bitnami's [Sealed Secrets](https://github.com/bitnami/sealed-secrets) controller,
which holds a private key on each cluster and unseals SealedSecrets into ordinary Secrets there. You seal a value
with `kubeseal` and the cluster's public certificate, and the ciphertext is all that goes in your Application, or in
Git: nobody without the cluster's key can read it, KubeVela included.

The addon's one definition is the `v1alpha1` API line of the `sealed-secrets` crate, so an Application names it in
full, as `sealed-secrets/v1alpha1/secret`; the installed definition is `sealed-secrets-v1alpha1-secret`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named, and the
[component's reference page](/addons/catalog/sealed-secrets/definitions/sealed-secrets-v1alpha1-secret) for its fields.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable sealed-secrets
```

This installs the Sealed Secrets chart `2.22.0` from `https://bitnami.github.io/sealed-secrets` into `kube-system`,
named `sealed-secrets-controller`, on every cluster, or the ones `clusters` names. Those are the name and namespace
`kubeseal` looks for, so it works with no flags:

```shell
vela status addon-sealed-secrets -n vela-system
kubeseal --fetch-cert
```

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `chartInstall=false` installs the definition
alone, for a cluster that already runs the controller some other way, such as upstream's `controller.yaml`.

`version` takes an exact chart version, `2.19.0` or later. A range is refused, since the CRD comes from one release.
Upstream supports only its newest release, so keep up with it.

### The CRD

Helm never upgrades a chart's `crds/`, so the chart installs without its CRD, and a Job ahead of it applies the
SealedSecret CRD from the chart's release tag on GitHub, with server-side apply, on every install and upgrade. Each
cluster needs to reach `raw.githubusercontent.com`, or a mirror with the same layout named in `crdsURL`.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart as a Flux HelmRelease, and needs the fluxcd addon 4.0.0 or later;
`installWith=argo` writes an Argo CD Application, and needs the argocd addon 1.0.0 or later. Both are in the
experimental registry, and the addon enables either dependency when it is missing. Switching installer keeps the
controller's keys, since they were never part of the release.

```shell
vela addon enable sealed-secrets installWith=flux
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/sealed-secrets/parameters) page.
For a chart setting with no parameter, such as `additionalNamespaces`, `watchForSecrets` or the `ingress` for the
certificate, the hidden `values` parameter passes
[chart values](https://github.com/bitnami/sealed-secrets/blob/helm-v2.22.0/helm/sealed-secrets/values.yaml) as they
are. They override what the parameters set. Nothing checks them, so use it at your own risk.

The controller runs one replica, as the chart has it: it has no leader election, so there's no high availability to
turn on. A restart only delays unsealing by a few seconds; nothing is lost.

`monitoring=true` adds a ServiceMonitor and the chart's alert for a SealedSecret that hasn't unsealed for 10 minutes,
and needs the [prometheus addon](/addons/catalog/prometheus/).

Already running Sealed Secrets? See [Already running](#already-running) below, and
[Already running sealed-secrets?](/addons/catalog/sealed-secrets/already-running) for a Helm release, an Argo CD
Application or a Flux HelmRelease.

## Sealing a secret

Seal against the cluster the Secret will live on, for the name and namespace it will have. One value at a time:

```shell
echo -n 's3cr3t' | kubeseal --raw --namespace shop --name db-credentials
```

Or a whole Secret, built locally and never applied:

```shell
kubectl create secret generic db-credentials -n shop --dry-run=client -o yaml \
  --from-literal=username=orders --from-literal=password='s3cr3t' |
  kubeseal -o yaml | yq .spec.encryptedData
```

Put what it prints in the component's `encryptedData`, and read the Secret by name as you would any other:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: db-credentials
      type: sealed-secrets/v1alpha1/secret
      properties:
        encryptedData:
          username: AgBy3i4OJSWK+PiTySYZZA9rO43cGDEq7xh2KsdgPLvYXfBK0Ywh35DuoqKSwWt2tnpkIdJ6ex0Nvar1F3mQhbEkLM5nDlqYCt7u
          password: AgAWx8Ij3FcqU5rKzpH1lXuoFQ6YyjaIBvtR8tq0g2fzWdN4cKb2Pvwy+eHr7Jm9aDs1o5iLtUZQXyM0O3n6gVhEkR0pTqCs
    - name: storefront
      type: webservice
      properties:
        image: nginx:1.27-alpine
        env:
          - name: DB_PASSWORD
            valueFrom:
              secretKeyRef:
                name: db-credentials
                key: password
```

To change one value, seal it again the same way and update the Application: the controller rewrites the Secret, and
the other keys stay as they were. A pod reads a Secret's environment only at start, so restart it, or put the
[reloader addon](/addons/catalog/reloader/)'s `restart-on-change` trait on the workload to have that done for you.

### Scopes

A sealed value is bound to where it may be unsealed, chosen with `kubeseal --scope` and given to the component as
`scope`. The two must match.

| `scope` | Unseals as | Use it for |
| --- | --- | --- |
| `strict` (default) | this name, in this namespace | nearly everything: a copied value is useless anywhere else |
| `namespace-wide` | any name, in this namespace | renaming a Secret without resealing |
| `cluster-wide` | any name, in any namespace | a value several namespaces share |

A topology policy that moves a component to another namespace moves a strict SealedSecret out of the place it was
sealed for, and it won't unseal there. Seal it for the namespace it lands in, or namespace-wide for that namespace.

### When it won't unseal

The component's status carries the controller's message. "no key could decrypt" means the value was sealed for
another name, namespace, scope or cluster: the status says which name, namespace and scope to reseal for. "already
exists and is not managed by SealedSecret" means a Secret of that name was there first. To hand it over, annotate
it, then restart the controller: it has given up retrying by then, and only tries again on a change to the
SealedSecret or a restart.

```shell
kubectl -n shop annotate secret db-credentials sealedsecrets.bitnami.com/managed=true
kubectl -n kube-system rollout restart deployment sealed-secrets-controller
```

Annotate it before deploying the component and there's nothing to restart.

The same is in `kubectl get sealedsecrets -n shop`, and in the controller's log in `kube-system`.

## Fleets

Each cluster makes its own key, so a value sealed for one cluster won't unseal on another. That's the safe default:
a leaked ciphertext is good for one cluster only. There are two ways to run one Application across a fleet.

**A value per cluster.** Seal each value against each cluster (`kubeseal --fetch-cert` with that cluster's
kubeconfig, then `kubeseal --cert`), and give each cluster its own `encryptedData` with an override policy:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: fleet-api
  namespace: shop
spec:
  components:
    - name: api-token
      type: sealed-secrets/v1alpha1/secret
      properties:
        encryptedData:
          token: AgA1b2C3d4E5f6G7h8I9j0K1l2M3n4O5p6Q7r8S9t0U1v2W3x4Y5z6A7b8C9d0E1f2G3h4I5j6K7l8M9n0O1p2Q3r4S5t6U7v8
  policies:
    - name: on-local
      type: topology
      properties:
        clusters: ["local"]
    - name: on-eu
      type: topology
      properties:
        clusters: ["eu-west"]
    - name: eu-token
      type: override
      properties:
        components:
          - name: api-token
            properties:
              encryptedData:
                token: AgB9z8Y7x6W5v4U3t2S1r0Q9p8O7n6M5l4K3j2I1h0G9f8E7d6C5b4A3z2Y1x0W9v8U7t6S5r4Q3p2O1n0M9l8K7j6I5h4G3
  workflow:
    steps:
      - name: deploy-local
        type: deploy
        properties:
          policies: ["on-local"]
      - name: deploy-eu
        type: deploy
        properties:
          policies: ["on-eu", "eu-token"]
```

**One key everywhere.** Put the same key on every cluster before enabling, and turn renewal off so no cluster moves
onto a key of its own. It costs you the per-cluster blast radius: anyone with the key reads every cluster's secrets.

1. Make a key pair once:

   ```shell
   openssl req -x509 -days 3650 -nodes -newkey rsa:4096 -keyout sealing.key -out sealing.crt -subj "/CN=sealed-secret/O=sealed-secret"
   ```

2. On each cluster, before the addon is enabled there:

   ```shell
   kubectl -n kube-system create secret tls sealed-secrets-shared --cert=sealing.crt --key=sealing.key
   kubectl -n kube-system label secret sealed-secrets-shared sealedsecrets.bitnami.com/sealed-secrets-key=active
   ```

3. Enable with renewal off, and seal with the one certificate:

   ```shell
   vela addon enable sealed-secrets keyRenewPeriod=0
   kubeseal --cert sealing.crt --raw --namespace shop --name api-token < token.txt
   ```

4. Keep `sealing.key` somewhere safe, then delete the local copy.

The addon never copies a key between clusters itself: a key in a parameter or in a distributed object would sit in
plain text in KubeVela's records.

## Which secret tool

| You have | Use |
| --- | --- |
| A secret store already (Vault, AWS Secrets Manager, Azure Key Vault) | the [external-secrets addon](/addons/catalog/external-secrets/): it pulls from the store, nothing in Git |
| No store, and values you want in Git or in the Application | Sealed Secrets: ciphertext in Git, the key on the cluster |
| A platform credential an admin types once (a registry login, a cloud key) | a KubeVela Config, made in VelaUX or with `vela config create` |

Addons that take a Secret by name, such as gitea's admin password or datadog-operator's API key, read it from a
SealedSecret just as well: seal it, strict, for the name and namespace that addon's docs give, and deploy it with
this component.

## Keys

The controller makes a new sealing key every 30 days (`keyRenewPeriod`) and keeps the old ones, so everything sealed
before still unseals; `kubeseal` seals with the newest. The keys are Secrets in `kube-system`, made by the
controller, not by Helm. Back them up: lose them and every SealedSecret is unreadable for good, with no way back.

```shell
kubectl -n kube-system get secret -l sealedsecrets.bitnami.com/sealed-secrets-key -o yaml > sealing-keys.yaml
```

Keep that file somewhere as safe as the secrets themselves. Applying it to a cluster before the addon is enabled
gives the new controller the same keys.

## Already running

Upstream's `controller.yaml` makes the same names in the same place, `sealed-secrets-controller` in `kube-system`,
with no Helm marks, so Helm refuses to install over it, before anything changes. Either:

- Keep yours, and enable with `chartInstall=false` for the component alone.
- Hand it over. Delete the manifest's controller and its access, keeping the CRD and the keys, then enable. The new
  controller picks up the same keys, so nothing needs resealing.

  ```shell
  kubectl -n kube-system delete deployment,serviceaccount sealed-secrets-controller
  kubectl -n kube-system delete service sealed-secrets-controller sealed-secrets-controller-metrics
  kubectl -n kube-system delete role sealed-secrets-key-admin sealed-secrets-service-proxier
  kubectl -n kube-system delete rolebinding sealed-secrets-controller sealed-secrets-service-proxier
  kubectl delete clusterrole secrets-unsealer
  kubectl delete clusterrolebinding sealed-secrets-controller
  vela addon enable sealed-secrets
  ```

  Never delete the CRD: that deletes every SealedSecret, and Kubernetes then deletes every Secret they own.

## Disabling

```shell
vela addon disable sealed-secrets
```

KubeVela refuses while an Application uses the `secret` component, naming it. `--force` disables anyway, and those
Applications keep their SealedSecrets and Secrets, as below.

Disabling uninstalls the controller. It leaves, on every installer and every cluster:

- The sealing keys in `kube-system`, which the controller made and Helm never knew. Enabling again picks them up, so
  everything sealed before unseals again.
- The SealedSecret CRD, every SealedSecret, and the Secrets they wrote. Nothing unseals a changed SealedSecret until a
  controller is back.

To remove the CRD, and with it every SealedSecret and the Secrets they own, once nothing uses them:

```shell
kubectl delete crd sealedsecrets.bitnami.com
```

To remove the keys, once you're sure nothing sealed with them is wanted, with a backup kept:

```shell
kubectl -n kube-system delete secret -l sealedsecrets.bitnami.com/sealed-secrets-key
```
