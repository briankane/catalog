---
title: trust-manager
---

The trust-manager addon installs [trust-manager](https://cert-manager.io/docs/trust/trust-manager/), the cert-manager
project's tool for distributing trust. You give it the CA certificates your apps should trust, your organisation's
own roots, a cert-manager CA's root, the public roots, and it writes them as one PEM bundle into a ConfigMap in every
namespace, or those you pick, and keeps it current as the sources change. The addon's `trust` trait then mounts that
bundle into a component and points `SSL_CERT_FILE` at it, so calls to a service behind your private CA just work.

The addon's two definitions are the `v1alpha1` API line of the `trust-manager` crate, so an Application names them in
full, as `trust-manager/v1alpha1/bundle` and `trust-manager/v1alpha1/trust`; the installed definitions are
`trust-manager-v1alpha1-bundle` and `trust-manager-v1alpha1-trust`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named, and the
reference pages for the [bundle component](/addons/catalog/trust-manager/definitions/trust-manager-v1alpha1-bundle)
and the [trust trait](/addons/catalog/trust-manager/definitions/trust-manager-v1alpha1-trust) for their fields.

## Install

The addon is in the catalog's experimental registry, which the first command below adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable trust-manager
```

This installs the trust-manager chart `v0.26.0` from `https://charts.jetstack.io` into `cert-manager`, on every
cluster, or the ones `clusters` names. trust-manager's webhook gets its certificate from cert-manager, so enabling it
enables the [cert-manager addon](/addons/catalog/cert-manager/guide) 3.0.0 or later first, if it isn't already, on the
same clusters.

```shell
vela status addon-trust-manager -n vela-system
kubectl get bundles
```

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `chartInstall=false` installs the definitions
alone, with no cert-manager, for a cluster that already runs trust-manager some other way.

`version` takes an exact chart version, `v0.26.0` or later, or a range within one minor, such as `~v0.26.0`. A range
upgrades trust-manager whenever a newer chart in it is published, hence the exact default. v0.26.0 is the floor
because it's the first whose public CA package leaves out the compromised eMudhra roots; keep up with trust-manager's
releases, since that package is part of every trust store that takes the public roots.

### The trust namespace

trust-manager reads a Bundle's sources from one namespace only, its trust namespace, and may read every Secret there.
The addon sets it to `cert-manager`, where a cert-manager ClusterIssuer of kind CA keeps its key pair, so a Bundle can
name that Secret as it is. `trustNamespace` moves it; the namespace must exist before the addon is enabled. A namespace
of trust-manager's own, holding only copies of your roots, gives it the least to read, at the cost of copying them in.

### Installing with Flux or Argo CD

`installWith=flux` installs the chart through a Flux HelmRelease (needs the fluxcd addon 4.0.0 or later), and
`installWith=argo` through an Argo CD Application (needs the argocd addon 1.0.0 or later), which leaves the webhook CA
cert-manager injects alone, so the Application stays in sync. Either addon is enabled first if it isn't already.

### Parameters

The [parameters page](/addons/catalog/trust-manager/parameters) lists every parameter. `values` takes any of the
chart's own [values](https://github.com/cert-manager/trust-manager/blob/v0.26.0/deploy/charts/trust-manager/README.md),
applied over what the parameters set, such as `app.targetNamespaces` to limit trust-manager to a few namespaces, or
`filterExpiredCertificates`. The chart checks its values against its schema, so a misspelt key fails the install
rather than being ignored.

## Getting your CA certificates in

A Bundle names its sources, and trust-manager reads them itself: no certificate is ever written into an Application,
so none lands in KubeVela's records either. There are three kinds of source.

- **A ConfigMap or Secret you make in the trust namespace.** The usual way for your organisation's own roots, made
  once by hand or from Git:

  ```shell
  kubectl -n cert-manager create configmap org-roots-pem --from-file=roots.pem=./org-roots.pem
  ```

  Name one, or give a label selector to take every one that carries the label.
- **A cert-manager CA's Secret.** A ClusterIssuer of kind CA (cert-manager's `issuer` component with `scope: cluster`
  and `ca.secretName`) signs with a key pair kept in `cert-manager`. Name that Secret and the key holding the root,
  usually `ca.crt`, or `tls.crt` when it holds the root alone. trust-manager reads the certificates only.
- **The public roots**, the ones Debian trusts, with `defaultCAs: true` on the Bundle, for apps that also call out to
  the internet.

Two things are worth knowing before pointing a Bundle at a live CA, as trust-manager's own docs say. Trust the root,
never an intermediate, or the intermediate can't be rotated without breaking every client. And when a CA's Secret is
rotated to a new root, the Bundle trusts the new one and drops the old one at once, so certificates the old root
signed stop being trusted. Copying the root into its own ConfigMap, and adding the new one beside it before a
rotation, avoids that.

## Trusting it in your apps

The `bundle` component writes a ConfigMap named after itself, with the bundle under `trust-bundle.pem`, into every
namespace it targets. The `trust` trait mounts that ConfigMap's directory into a component's containers, at
`/etc/trust-bundle`, and points `SSL_CERT_FILE` at the file:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: org-trust
  namespace: platform
spec:
  components:
    - name: org-roots
      type: trust-manager/v1alpha1/bundle
      properties:
        defaultCAs: true
        secrets:
          - name: org-ca
            key: ca.crt
        namespaces:
          matchLabels:
            trust: org
---
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: storefront
      type: webservice
      properties:
        image: curlimages/curl:8.11.1
        cmd: ["sleep", "infinity"]
      traits:
        - type: trust-manager/v1alpha1/trust
          properties:
            bundle: org-roots
            env:
              - SSL_CERT_FILE
              - CURL_CA_BUNDLE
```

Label the namespace with `kubectl label namespace shop trust=org`, and the ConfigMap `org-roots` appears there.

`SSL_CERT_FILE` replaces the trust store of Go, and of OpenSSL in its default setup (Python's `ssl`, Ruby), so a Bundle
for apps that also reach the internet needs `defaultCAs: true`, as above. Not every client reads it: curl built with a
CA file of its own, as most images ship it, reads `CURL_CA_BUNDLE` instead, which is why the example sets both; Node
adds to its own with `NODE_EXTRA_CA_CERTS`, and Python's requests reads `REQUESTS_CA_BUNDLE`. The trait's `env` sets
whichever your stack reads. Because the whole directory is mounted, not one file over the
image's own, a changed bundle reaches running pods within a minute or so; an app that reads its trust store only at
start needs a restart, which the [reloader addon](/addons/catalog/reloader/guide)'s trait can do on a change to the
ConfigMap.

For Java, ask the Bundle for a JKS copy with `jks: {}` and point the JVM at it in the component's own settings, such
as `JAVA_TOOL_OPTIONS=-Djavax.net.ssl.trustStore=/etc/trust-bundle/bundle.jks`. Its password is trust-manager's
default, `changeit`: a trust store holds public certificates only.

A Bundle is cluster scoped, and its ConfigMap takes its name in every namespace it targets. If a ConfigMap of that name
is already there, trust-manager takes it over: it adds the bundle beside the keys already in it and makes the Bundle
its owner, so **deleting the Bundle later deletes that ConfigMap, the app's own keys with it**. Give bundles names of
their own, such as `org-roots`, never a name an app might use for its own configuration, and keep the `bundle`
component to platform teams, through definition restrictions or a policy.

## Fleets

trust-manager runs on every cluster the addon goes to, and reads sources from that cluster's trust namespace. A Bundle
deployed to several clusters needs its sources on each: make the ConfigMap on each cluster, or give each cluster's
cert-manager the same CA key pair. A cluster with no trust-manager leaves the component waiting.

## Already running

A plain `helm install trust-manager jetstack/trust-manager -n cert-manager`, as trust-manager's docs give it, is taken
over in place. See [Already running trust-manager?](./already-running.md) for that, and for releases Argo CD or Flux
already manage.

## Disabling

```shell
vela addon disable trust-manager
```

KubeVela refuses while an Application uses either definition, naming it, and refuses to disable cert-manager while
trust-manager is enabled.

Disabling uninstalls trust-manager. It leaves, on every installer and every cluster:

- The Bundle CRD, every Bundle, and every ConfigMap the Bundles wrote, which stop being updated. `keepCRDs=false`
  removes the CRD on uninstall instead, and with it every Bundle and every ConfigMap they own, so pods mounting one
  won't start again.
- `trust-manager-tls` in `cert-manager`, the webhook's certificate, which cert-manager never deletes.
- Your sources, which were never the addon's.

To remove them by hand, Bundles first (each takes its ConfigMaps in every namespace with it):

```shell
kubectl delete bundles --all
kubectl delete crd bundles.trust.cert-manager.io
kubectl -n cert-manager delete secret trust-manager-tls
```
