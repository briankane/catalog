---
title: Agent Substrate
---

The agent-substrate addon installs [Agent Substrate](https://github.com/agent-substrate/substrate), which runs AI agents
in sandboxes: each agent's code runs under gVisor or in a microVM, many to a worker pod, snapshotted to an object store
while idle and woken on its next request. Every agent gets an identity of its own from pod certificates, and its
requests leave through an egress gateway that adds the credentials it needs, so the agent never holds them.

It's what [kagent](/addons/catalog/kagent/) 1.x runs its agents on. Enable this addon first, then kagent with
`line=1.x`.

The addon gives platform teams two definitions, the `v1alpha1` API line of the `agent-substrate` crate:

| Definition | Type | What it does |
| --- | --- | --- |
| [`agent-substrate/v1alpha1/worker-pool`](/addons/catalog/agent-substrate/definitions/agent-substrate-v1alpha1-worker-pool) | component | A pool of worker pods in a namespace, running agent sandboxes of one class |
| [`agent-substrate/v1alpha1/sandbox-config`](/addons/catalog/agent-substrate/definitions/agent-substrate-v1alpha1-sandbox-config) | component | The runtime assets of a sandbox class, in versions |

An Application names each one in full, as `agent-substrate/v1alpha1/worker-pool`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named.

:::caution
This addon is experimental. Agent Substrate's charts come from the kagent-dev fork's registry,
`oci://ghcr.io/kagent-dev/substrate/helm`, until the project publishes its own.
:::

## Before you enable it

### Kubernetes 1.35 or later, with pod certificates

Agent Substrate's signer issues every workload's identity as a pod certificate, and the API server, signer and atelet
read ClusterTrustBundles. Both APIs are served with no flags from Kubernetes 1.37. On 1.35 and 1.36 they're beta and
off by default, so turn them on by hand:

| Component | Flags |
| --- | --- |
| kube-apiserver | `--feature-gates=ClusterTrustBundle=true,ClusterTrustBundleProjection=true,PodCertificateRequest=true` and `--runtime-config=certificates.k8s.io/v1beta1=true` |
| every kubelet | `--feature-gates=ClusterTrustBundleProjection=true,PodCertificateRequest=true` |

On k3s, for example, pass them as `--kube-apiserver-arg` and `--kubelet-arg`. Managed clusters differ: check whether
yours lets you set them before you try.

The addon checks before it installs anything. Its `preflight` step reads which version of each API the cluster serves,
every node's kubelet version, and on 1.35 and 1.36, each kubelet's own feature gates, through a short Job in
`vela-system` whose access goes once it has finished. It names exactly what is missing, all at once, for example:

```
cluster serves no PodCertificateRequest API: Kubernetes 1.37 serves certificates.k8s.io/v1 with no flags; on 1.35 or 1.36, turn on the API server's PodCertificateRequest feature gate and --runtime-config=certificates.k8s.io/v1beta1=true
```

```
kubelets on Kubernetes 1.35 and 1.36 need --feature-gates=ClusterTrustBundleProjection=true,PodCertificateRequest=true to project pod certificates: k3d-dev-agent-0 lacks ClusterTrustBundleProjection PodCertificateRequest
```

### A PostgreSQL database

Agent Substrate keeps its atespaces, actors and policies in PostgreSQL. It needs two roles and their login users, and
a schema the owner role owns:

| Name | Kind | Does |
| --- | --- | --- |
| `substrate_owner` | role, no login | owns the schema; runs the migrations |
| `substrate_readwrite` | role, no login | every query; reads and writes the owner's tables by default privileges |
| `substrate_owner_user`, `substrate_readwrite_user` | login users, `NOINHERIT` | each takes its role on connecting |
| `substrate` | schema | owned by `substrate_owner` |

By default the addon makes it with the [CloudNativePG](/addons/catalog/cloudnative-pg/) addon, which it enables
too: a cluster named `substrate-postgres` in `ate-system`, one instance on a 10Gi volume (`database.instances`,
`database.storageSize`, `database.storageClass`). The cluster runs the same setup as Agent Substrate's own
[setup.sql](https://github.com/kagent-dev/substrate/blob/v1.0.1/pkg/postgressetup/setup.sql) once, as it is made, and
the operator keeps the two logins. Their passwords are made in the cluster by a Job, in `substrate-postgres-owner`
and `substrate-postgres-readwrite`, each with the whole connection string under `uri`, which the API server reads.
No password or connection string passes through the addon, its Application or its Helm releases.

The connection is encrypted (`sslmode=require`) but the API server doesn't check the database's certificate: the
chart can't mount CloudNativePG's CA. A network policy admits the database's operator, its own instances and the API
server past `ate-system`'s default deny, and nothing else.

#### Your own database

Set `database.provider=external` to bring your own. Agent Substrate's setup.sql makes the roles and schema,
idempotently. Run it as a database administrator, with passwords of your choosing:

```shell
psql "$ADMIN_URL" --no-psqlrc --set=ON_ERROR_STOP=1 --single-transaction \
  --set=substrate_schema=substrate \
  --set=substrate_owner_role=substrate_owner --set=substrate_owner_user=substrate_owner_user \
  --set=substrate_owner_password="$OWNER_PASSWORD" \
  --set=substrate_readwrite_role=substrate_readwrite --set=substrate_readwrite_user=substrate_readwrite_user \
  --set=substrate_readwrite_password="$READWRITE_PASSWORD" \
  --file=setup.sql
```

Then put the two connection strings in Secrets in `ate-system`, under these keys:

```shell
kubectl create namespace ate-system
kubectl -n ate-system create secret generic substrate-postgres-owner \
  --from-literal=ownerConnectionString="postgres://substrate_owner_user:$OWNER_PASSWORD@db.example.com:5432/agents?sslmode=require"
kubectl -n ate-system create secret generic substrate-postgres-readwrite \
  --from-literal=readWriteConnectionString="postgres://substrate_readwrite_user:$READWRITE_PASSWORD@db.example.com:5432/agents?sslmode=require"
```

The addon's bootstrap Job checks the Secrets are there and waits for them, so you can make them after enabling it
too: until then it says `waiting for Secret ate-system/substrate-postgres-owner with the key ownerConnectionString`,
and no chart installs. Other Secret names are `database.ownerSecret` and `database.readWriteSecret`. Give Agent
Substrate a database of its own, or at least a schema and users of its own; kagent 1.x needs its own the same way.

To sign in with pod certificates instead of passwords, set `database.clientCertificates=true`: the API server then
gets certificates for `substrate_owner_user` and `substrate_readwrite_user` from the signer's postgres CA, which your
database must trust, and the connection strings name the files under `/run/postgres.podcert.ate.dev`.

Other roles and a schema, either way, are `database.ownerRole`, `database.readWriteRole` and `database.schema`.

## Install

```shell
vela addon enable agent-substrate
```

This installs four charts at 1.0.1, in order, into `ate-system` on the hub:

| Chart | Runs |
| --- | --- |
| `substrate-crds` | the WorkerPool, SandboxConfig and CSIDriverConfig CRDs |
| `substrate-podcert` | the pod-certificate signer, `podcertificate-controller` |
| `substrate-atelet` | `atelet`, a DaemonSet that runs the sandboxes on each node |
| `substrate` | the API server, controller, identity provider, egress gateway and router, and the bundled RustFS |

atelet upgrades ahead of the API server, as Agent Substrate's version skew policy asks; the substrate chart's own
atelet is off. The signer runs in `ate-system` with everything else, where Agent Substrate's own installer puts it in
a namespace of its own.

Check it is running:

```shell
vela status addon-agent-substrate -n vela-system
```

Pass `clusters` to install it elsewhere, such as `clusters='{local,edge-1}'`: each cluster runs its own Agent
Substrate, with its own database, and the preflight checks each.

### What the bootstrap Job makes

The charts read CA pools, signing keys and settings they don't make themselves. Before any chart installs, a Job in
`vela-system` makes each one in `ate-system` that's missing, with `kubectl ate` 1.0.1 downloaded from the release and
checked against the checksum the addon pins:

| Made | For |
| --- | --- |
| `service-dns-ca-pool`, `pod-identity-ca-pool`, `postgres-ca-pool` | the signer's CA pools, for service names, workload identities and database logins |
| `actor-id-ca-pool`, `actor-id-ca-certs`, `actor-id-jwt-pool` | each agent's identity, as a certificate and as a JWT |
| `egress-mitm-ca-pool` | the egress gateway, which adds credentials to agents' requests |
| `ate-api-authentication` | the API server's settings for checking Kubernetes tokens, from the cluster's issuer |
| `rustfs-credentials` | atelet's copy of the bundled RustFS's keys, with `objectStore=bundled` |

Every key is made inside the Job and stays in its Secret: none passes through the Application. The Job's access is a
Role in `ate-system` that may create Secrets and ConfigMaps there and read only those it makes or checks. Nothing it
made is ever replaced, so a re-enable or upgrade keeps every identity issued.

Point `bootstrap.kubectlAteURL` at a mirror of the release, and `bootstrap.image` at a mirror of the Job's image,
where the cluster can't reach GitHub or Docker Hub.

### Where idle agents are kept

| `objectStore` | Snapshots go to | Notes |
| --- | --- | --- |
| `bundled` (default) | a RustFS in `ate-system` | For trying it: RustFS runs with the substrate chart's fixed development keys. The addon refuses keys of your own in `values` |
| `s3` | an S3 bucket, `s3.bucket` in `s3.region` | The nodes' own identity by default (IRSA, EKS Pod Identity, the instance role), or a Secret in `ate-system` with `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` named by `s3.credentialsSecret`. `s3.endpoint` and `s3.pathStyle` for an S3-compatible store |
| `gcs` | a Google Cloud Storage bucket, `gcs.bucket` | Moved by the Google service account `gcs.transferServiceAccount` |

```shell
vela addon enable agent-substrate objectStore=s3 s3.bucket=agent-snapshots s3.region=eu-west-1
```

kagent 1.x keeps its agents' snapshots under `s3://ate-snapshots/kagent/` by default, the bundled RustFS's bucket; set
its `snapshotLocation` to your bucket when you choose another store.

### Who may call it

Agent Substrate trusts callers by SPIFFE ID, which it gives each workload from its namespace and ServiceAccount.
`clients` lists them:

| Field | Grants |
| --- | --- |
| `owner` | global owner of the API: may create and delete atespaces and everything in them |
| `ingress` | may reach the agents it runs, through its router |
| `databaseUsers` | may get a login certificate for these PostgreSQL users from the signer |

The default is kagent's controller, `kagent/kagent-controller`, as an owner that reaches agents, which kagent 1.x
needs. Setting `clients` replaces it, so list kagent's controller too if you run kagent. Each client's namespace also
needs the label `ate.dev/api-access=true`, which the kagent addon sets on its own.

`cliAccess` (on by default) makes the shared `ate-client` ServiceAccount in `ate-system` an owner too, so
`kubectl ate` works with its default credentials. Whoever can get a token for that ServiceAccount then owns every
atespace: turn it off where that's too wide.

`credentialAccess` says which namespaces' Secrets each atespace's egress gateway may read, to add credentials to an
agent's requests. The default lets the `kagent` atespace read Secrets in `kagent`. An empty list lets none read any.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/agent-substrate/parameters) page.

For a chart setting with no parameter, the hidden `values` parameter is a free-form override of each chart's values,
keyed by chart name and applied over what the parameters set, e.g. `values.substrate.ateApi.logLevel=debug`. Nothing
checks it beyond refusing the bundled RustFS's keys and the substrate chart's own atelet, so use it at your own risk.

The addon keeps the CRDs when it is disabled, so worker pools and sandbox configs survive. Set `keepCRDs=false` to
have them removed with the addon.

### Installing with Flux or Argo CD

The charts install with KubeVela's built-in `helmchart` component by default. `installWith=flux` hands them to Flux
(the fluxcd addon 4.0.0 or later), and `installWith=argo` to Argo CD (the argocd addon 1.0.0 or later). Both pull the
charts from the OCI registry, and a `version` range within 1.x, such as `~1.0.1`, works with either. The vela installer
pulls an OCI chart by its exact version, so it refuses a range.

## Disabling it

```shell
vela addon disable agent-substrate
```

This uninstalls the charts. It leaves behind:

- the CRDs, unless `keepCRDs=false`;
- the `ate-system` namespace, with the CA pools, keys and database Secrets in it, since every identity Agent
  Substrate has issued rests on them. Enabling the addon again takes the namespace back and reuses all of it;
- the `gvisor-default` sandbox config, which carries a finalizer only Agent Substrate's controller removes, and the
  controller goes with the addon. Enabling the addon again takes it back;
- the CloudNativePG cluster `substrate-postgres`, with its volumes and the Secrets holding its passwords. Enabling the
  addon again takes it back. Delete it yourself (`kubectl -n ate-system delete clusters.postgresql.cnpg.io
  substrate-postgres`) to drop the data; an external database the addon never touched.

Delete `ate-system` yourself to start over with new identities. With `keepCRDs=false`, the SandboxConfig CRD waits on
`gvisor-default`'s finalizer, so clear it once the addon is gone:

```shell
kubectl patch sandboxconfig gvisor-default --type=json -p '[{"op":"remove","path":"/metadata/finalizers"}]'
```

## Limitations

- Agent Substrate 1.0 only: a 2.x chart is refused until the addon has definitions for it.
- An Agent Substrate installed by its own installer, `ate-setup`, is refused by the preflight: remove it first, or
  leave that cluster out.
- The CloudNativePG database signs in with passwords: pod-certificate logins need an external database that trusts
  the signer's CA.
