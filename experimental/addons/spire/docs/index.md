---
title: SPIRE
---

The spire addon installs [SPIRE](https://spiffe.io/docs/latest/spire-about/), the reference implementation of
[SPIFFE](https://spiffe.io/), from the [hardened charts](https://github.com/spiffe/helm-charts-hardened). SPIRE gives
each workload a short-lived, automatically rotated identity, a SPIFFE ID such as
`spiffe://prod.example.com/ns/payments/sa/api`, as an X.509 certificate for mutual TLS and as a JWT for calling APIs.
Pods get it from the SPIFFE Workload API, a socket on their node, with no secret to mount and none to rotate.

A SPIRE server per cluster signs the identities. An agent on every node attests each pod by asking the kubelet who it
is, and hands it its identity through the CSI driver. The controller-manager turns ClusterSPIFFEID objects into
SPIRE's registration entries, so who gets which identity is Kubernetes objects too.

The definitions are the `v1alpha1` API line of the `spire` crate, so an Application names each one in full, as
`spire/v1alpha1/workload-api`; the installed definition is `spire-v1alpha1-workload-api`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/spire/).

| Definition | Type | What it does |
| --- | --- | --- |
| `spire/v1alpha1/workload-api` | Trait | Mounts the Workload API in a workload's pods and marks them for an identity |
| `spire/v1alpha1/spiffe-id` | Component | A named identity, `spiffe://<trust domain>/<path>`, for the pods a selector names. vela-system only |
| `spire/v1alpha1/federation` | Component | Trusts another trust domain, by its bundle endpoint. vela-system only |

## Install

The addon is in the catalog's experimental registry, which the first command below adds. A trust domain is required:

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable spire trustDomain=prod.example.com
```

This installs the `spire-crds` chart `0.6.1`, then the `spire` chart `0.31.1` (SPIRE 1.16), released in `spire-mgmt`.
The server runs in `spire-server`, the agents and the CSI driver in `spire-system`, and the OIDC discovery provider in
`spire-oidc`; the chart makes each namespace, at the Pod Security level it needs. Check it's running:

```shell
vela status addon-spire -n vela-system
```

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `version` takes any 0.31 release of the chart,
exact or a range such as `~0.31.1`: the CRDs chart is paired with that minor, so 0.32 comes with a new version of the
addon. The chart supports moving one minor at a time, and SPIRE's datastore migrates forward only, so an upgrade that
skips a minor or goes back is refused.

### The trust domain

The trust domain is the root of every SPIFFE ID the server issues and the name other trust domains federate with: a DNS
name in lower case, with no scheme, port or path, such as `prod.example.com`. Pick one per environment that you own,
since federation partners see it. The chart's placeholder `example.org` is refused.

It can't change once the addon is installed: every identity and every federation is issued under it, so a change would
take each one away at once. The addon refuses the change; to move, disable the addon and enable it again with the new
one, with `keepDataOnDisable` off.

### Who gets an identity

By default only pods the `workload-api` trait marks get one, and their SPIFFE ID comes from where they run:
`spiffe://<trust domain>/ns/<namespace>/sa/<service account>`. That is the default identity, and `defaultIdentity`
chooses it:

| `defaultIdentity` | Gets the default identity |
| --- | --- |
| `labelled` (the default) | pods carrying `spire.oam.dev/workload-api: "true"`, which the trait adds |
| `all` | every pod in the cluster, as the chart does by default |
| `none` | no pod: only `spiffe-id` components give identities |

A `spiffe-id` component gives a named identity on top, such as `spiffe://prod.example.com/payments/api`. See
[Identities](/addons/catalog/spire/identities).

### The datastore

The server keeps its registration entries and attested nodes in a database. `datastore` picks it:

| `datastore` | Where | Replicas |
| --- | --- | --- |
| `sqlite` (the default) | a file on the server's volume | 1 |
| `cloudnativePG` | a PostgreSQL cluster named `spire-db` in `spire-server`, run by [CloudNativePG](/addons/catalog/cloudnative-pg/) | up to 7 |
| `postgres` | a PostgreSQL database you run | up to 7 |

With `cloudnativePG`, enabling spire enables the cloudnative-pg addon first, and the database is released with the
spire chart:

```shell
vela addon enable spire trustDomain=prod.example.com datastore=cloudnativePG replicas=3
```

CloudNativePG writes the database password into the Secret `spire-db-app`, and the server reads it from there as an
environment variable. With `postgres`, `postgres.passwordSecret` names a Secret in `spire-server` holding it. Either
way, the password is never in an Application, its revisions or a ResourceTracker; the addon refuses
`dataStore.sql.password` in `values` for that reason. The server checks the database's certificate (`sslMode:
verify-full`), against CloudNativePG's CA or the one `postgres.rootCASecret` names.

More than one replica on sqlite is refused: the file is on one server's volume.

### The CA

The server signs identities with its own CA, a self-signed root it keeps on its volume (`keyManager: disk`) and rotates
every `ttl.ca`, a day by default. `keyManager=memory` keeps the keys in memory only, so a restart makes a new CA.

`upstreamAuthority=certManager` has a cert-manager issuer sign SPIRE's CA instead, so the trust anchor is your PKI's and
SPIRE holds an intermediate. It enables the cert-manager addon first and needs an issuer that signs CA certificates,
such as a `ca` ClusterIssuer:

```shell
vela addon enable spire trustDomain=prod.example.com upstreamAuthority=certManager certManager.issuer=platform-ca
```

The addon never makes a root CA itself, and refuses an upstream key in `values`. A cloud KMS for the server's keys goes
through `values`, with its credentials in an existing Secret (`existingSecret`) or the workload's cloud identity: an
access key in `values` is refused.

### Lifetimes

| Parameter | Default | Lifetime of |
| --- | --- | --- |
| `ttl.ca` | `24h` | the server's CA |
| `ttl.x509` | `4h` | each X.509-SVID |
| `ttl.jwt` | `1h` | each JWT-SVID |

An X.509-SVID that outlives half the CA's lifetime is refused: SPIRE rotates the CA at half its life, and a certificate
can't outlive the CA that signed it.

### OIDC discovery

`oidcDiscovery`, on by default, serves the trust domain's OIDC discovery document and JWT signing keys from
`spire-spiffe-oidc-discovery-provider` in `spire-oidc`, inside the cluster only. Cloud providers can then accept
JWT-SVIDs in place of cloud credentials (AWS IAM roles, GCP workload identity federation, Azure workload identities),
once the document is reachable from them: expose it with an Ingress through `values`, under `spire-oidc`.

The provider is a release of its own, `spire-oidc`, of the same `spire` chart, installed after `spire` and removed
before it, in a namespace of its own. It reads the Workload API through the CSI driver, and a pod whose CSI driver has
gone can't finish terminating, so disabling waits for the provider's namespace to go, pods and all, before it removes
the driver.

### Nodes

The agents verify each pod with the kubelet on its node. `kubeletVerification` says how the agent checks the kubelet's
certificate: `skip` (the default, as the chart does), `auto`, `hostCert` or `apiServerCA`. The agents and the CSI driver
run on every node; `agentTolerations` lets them onto tainted ones, without which pods there get no identity.

### Clusters

The addon installs SPIRE on the hub by default. `clusters` names the clusters to install it on in its place:

```shell
vela addon enable spire trustDomain=prod.example.com clusters='{eu,us}'
```

With one cluster named, its trust domain is `trustDomain`. With more, each cluster is its own trust domain, named after
it: `eu.prod.example.com` and `us.prod.example.com`, joined by [federation](/addons/catalog/spire/federation) where
workloads must trust each other. SPIRE's nested and shared-trust-domain layouts need a kubeconfig for every member
cluster held on one of them, which the addon doesn't offer. More than one cluster needs `installWith: vela`.

The definitions install on the hub, where Applications are written.

### CRDs

The three CRDs (ClusterSPIFFEID, ClusterFederatedTrustDomain, ClusterStaticEntry) come from the `spire-crds` chart and
stay when the addon is disabled, with every identity and federation recorded in them. Delete them by hand only once you
won't enable the addon again:

```shell
kubectl delete crd clusterspiffeids.spire.spiffe.io clusterfederatedtrustdomains.spire.spiffe.io clusterstaticentries.spire.spiffe.io
```

### The checks

Two Jobs run on each cluster on every install, upgrade and parameter change, from the `ghcr.io/kubevela/addon-migrate`
image (`migration.image` names a mirror's copy). They read, and never write.

- Before anything is applied, a check refuses a cluster where SPIRE the addon didn't install already runs: two servers
  would fight over the CSI driver and the agents' socket. A plain `helm install` named `spire` in `spire-mgmt` is taken
  over in place. See [Already running SPIRE?](#already-running-spire).
- After the deploy, a check waits until the server is ready, an agent runs on every node, and the server has published
  its trust bundle.

A check that refuses keeps retrying, so the addon waits, unhealthy, until what it found is put right.
`vela status addon-spire -n vela-system` names the check that's waiting, and its Job's log says why:

```shell
kubectl -n vela-system logs job/addon-spire-verify-1a2b3c4d5e
```

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/spire/parameters) page. Some to know:

- `federation.enabled` opens the server's bundle endpoint, on `federation.port`, for other trust domains to fetch this
  one's bundle from.
- `caSubject` sets the CA's country and organization; the common name is the trust domain.
- `persistence` sizes the server's volume; `keepDataOnDisable` keeps it when the addon goes.
- `monitoring=true` makes PodMonitors for the server and agents, for the prometheus addon.
- `resources`, `tolerations`, `nodeSelector`, `affinity` and `priorityClassName` place the server.
- `values` is merged over the charts' values, keyed by chart (`spire-crds`, `spire`, `spire-oidc`), winning over the
  parameters. It is checked for credentials it would put in the Application: a database password, an upstream CA key,
  a KMS credential, another cluster's kubeconfig, or a Secret in `extraManifests`. `spire-oidc` takes
  `spiffe-oidc-discovery-provider` alone.

## Giving a workload its identity

The `workload-api` trait mounts the Workload API's socket into a workload's containers, through the CSI driver, and
sets `SPIFFE_ENDPOINT_SOCKET`, which the SPIFFE libraries and tools such as
[spiffe-helper](https://github.com/spiffe/spiffe-helper) and [Envoy](https://www.envoyproxy.io/) read. It marks the
pods too, so they get the default identity:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: payments
  namespace: payments
spec:
  components:
    - name: api
      type: webservice
      properties:
        image: ghcr.io/acme/payments-api:1.4.0
      traits:
        - type: spire/v1alpha1/workload-api
```

The pods get `spiffe://prod.example.com/ns/payments/sa/default`; give the component a ServiceAccount for an identity of
its own. The trait's status says where the socket is.

The trait works in any namespace: the identity it gives follows from where the pod already runs, so it grants nothing
new. Naming identities, and trusting other trust domains, are cluster-wide grants, so the `spiffe-id` and `federation`
components are for Applications in `vela-system`, which the platform team writes.

## Disabling

```shell
vela addon disable spire
```

Every workload with an identity loses it when SPIRE goes, so the addon refuses to go while any ClusterSPIFFEID,
ClusterFederatedTrustDomain or ClusterStaticEntry of its own exists, other than the chart's own default identity.
`vela addon disable` itself refuses while an Application uses the definitions; past that, KubeVela keeps the addon's
Application deleting, with nothing removed, and its status says what's left:

```text
failed to delete resource /ConfigMap/local/spire-server/spire-in-use: configmaps "spire-in-use" is forbidden:
ValidatingAdmissionPolicy 'spire-in-use-clusterspiffeids' with binding 'spire-in-use-clusterspiffeids' denied request:
ClusterSPIFFEID payments-api exists: the spire addon still serves it ...
```

Delete the Applications holding the `spiffe-id` and `federation` components, and the disable finishes on its own.

The server's namespace goes with its volume: the datastore, and with disk keys the CA. `keepDataOnDisable=true` keeps
`spire-server` and, with `cloudnativePG`, the database, so enabling the addon again picks up where it was, with the same
CA and registrations. The CRDs stay either way, and so does `spire-mgmt`, the Helm releases' namespace, empty.

## Already running SPIRE?

See [Already running SPIRE?](/addons/catalog/spire/already-running) for how the addon takes on an install it didn't make.
