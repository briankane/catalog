---
title: OpenBao
---

The openbao addon installs [OpenBao](https://openbao.org), the open source fork of HashiCorp Vault, run by the Linux
Foundation under the MPL-2.0 licence. It keeps your workloads' secrets out of Git, out of Applications and out of etcd,
and hands each pod only what its namespace may read.

On enable, the server unseals itself and sets itself up: Kubernetes sign-in, a key-value store at `secret/`, a role
every namespace's pods sign in with, which reads only that namespace's folder, and an admin role for you. Nobody is
handed a root token or unseal keys along the way. The addon's `openbao/v1alpha1/agent-inject` trait then writes
secrets into a component's pods as files.

The trait is the `v1alpha1` API line of the `openbao` crate, so an Application names it in full, as
`openbao/v1alpha1/agent-inject`; the installed definition is `openbao-v1alpha1-agent-inject`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named.

## Install

The addon is in the catalog's experimental registry:

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable openbao
```

This installs OpenBao `2.7.3` from the project's chart `0.30.8` at `https://openbao.github.io/openbao-helm`, into the
`openbao` namespace, on the hub alone: one store for the fleet. One server keeps its data on a 10Gi volume, beside
the agent injector. Check it's running and unsealed:

```shell
vela status addon-openbao -n vela-system
kubectl -n openbao exec openbao-0 -- bao status
```

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. With `clusters`, each cluster named gets a server
of its own, with its own unseal key and its own data; nothing is shared between them.

If OpenBao or Vault is already installed, read [What happens to a tool that's already
running](/addons/catalog/openbao/already-running) first.

## Unsealing

OpenBao encrypts everything it stores. At each start it needs a key to unseal, and the addon offers two ways, set once
by `unseal` at enable. It can't be changed after: moving data between seals is a migration done by hand, and the addon
refuses the change.

### static (the default)

The server reads its key from a file, a Secret mounted into its pod, so it unseals by itself on every start and can
set itself up at first start with no human step.

This is a trade, and worth weighing: **anyone who can read that Secret and the server's volume can read every secret
in OpenBao.** OpenBao's own docs recommend it where an existing source of trust already holds the key. So keep the
key where you already keep things you trust, and limit who may read Secrets in `openbao`.

The key is the Secret `unsealSecret` names, `openbao-unseal` by default, with one key, `key`: 32 random bytes written
as 64 hex characters. Make it in `vela-system` before you enable the addon, by hand or with whatever already writes
your Secrets, and the addon copies it beside the server:

```shell
kubectl create secret generic openbao-unseal -n vela-system --from-literal=key=$(openssl rand -hex 32)
```

`--from-literal` matters: OpenBao reads the key by its length, so a trailing newline from a file breaks it.

Skip it and the addon generates one in `openbao`. **Back it up straight away**, since the data can't be read without
it. Copying it to `vela-system` is a good place, as the addon then copies the same key back if `openbao` is ever
lost:

```shell
kubectl get secret openbao-unseal -n openbao -o jsonpath='{.data.key}' | base64 -d > openbao-unseal.key
kubectl create secret generic openbao-unseal -n vela-system --from-file=key=openbao-unseal.key
```

Once the key is in `openbao`, copied or generated, the addon never writes it again, so a different Secret made in
`vela-system` later can't take the place of the key the data was sealed with. Changing the key is a rotation, below.

The key stays when the addon is disabled, beside the volume, so enabling it again opens the same data.

A Job does the copy, so the key never passes through KubeVela, which records what it applies. What the copy Job,
`openbao-admin-copy`, may do:

- **Read one Secret.** In `vela-system` it may read only the Secret `unsealSecret` names.
- **Write Secrets in `openbao`.** Kubernetes RBAC can't limit `create` to one name, so its account may create any
  Secret in the `openbao` namespace; updating is limited to the key's name. Its Role and binding come with the chart.
- **Check the key.** A Secret in `vela-system` without `key` isn't copied: the Job's log says so and it checks again
  every 10 seconds.
- **Leave your own alone.** A Secret of that name you make in `openbao` yourself is used as it is.
- **Never replace the key.** Once it has copied or generated the key, the Job leaves it as it is on every run after.

With [External Secrets](/addons/catalog/external-secrets/), the key can come from a store backed by a cloud KMS
instead, which is the source of trust OpenBao's docs have in mind. Set `secretSource=external-secrets`, the store, and
where the key lives in it; the addon keeps it in `openbao` with an ExternalSecret, and needs the external-secrets
addon 1.0.0 or later:

```shell
vela addon enable openbao secretSource=external-secrets secretStore.name=platform unsealKey.key=openbao/unseal
```

`unsealKeyId` names the key, and OpenBao records it with what it seals. Rotating the key means running with the old
one as `previous_key` and the new one as `current_key` until OpenBao has resealed, which needs the server's
configuration through `values`; see OpenBao's [static seal](https://openbao.org/docs/configuration/seal/static/)
page.

### shamir

The server starts sealed and uninitialized, and you initialize it by hand. The unseal key shares go to the person
running the command, never to KubeVela:

```shell
vela addon enable openbao unseal=shamir
kubectl -n openbao exec -it openbao-0 -- bao operator init
kubectl -n openbao exec -it openbao-0 -- bao operator unseal    # once per share, up to the threshold
```

Nothing is set up for you: sign in with the root token `init` printed, and make the Kubernetes sign-in, the store and
the roles the rest of this page uses. The server also needs unsealing by hand after every restart. Until it is
unsealed it isn't Ready, so with `installWith=flux` or `argo` the addon waits for it: run the commands above while it
waits (Flux gives the install five minutes) and the install finishes. Missed it? Unseal, then
`vela workflow restart addon-openbao -n vela-system`.

## What's set up at first start

With the static seal, OpenBao runs these once, on an empty store, as a root token it makes itself, never returns and
revokes after:

| What | Where |
| --- | --- |
| Kubernetes sign-in | `auth/kubernetes`, checking service account tokens against this cluster |
| A key-value store, version 2 | `secret/` |
| Role and policy `apps` | any service account in any namespace; reads `secret/apps/<its namespace>/*` and nothing else |
| Role and policy `admin` | the service account `openbao-admin` in `openbao`; everything |

So a pod in `shop` reads `secret/apps/shop/...` and is refused anything else, which is the namespace tenancy KubeVela
already has. A failed first start leaves the store refusing to start again, so if it fails (the server's log says
`failed to initialize`), delete the claim, `data-openbao-0`, and the pod, and it starts over.

Set up anything else (more roles, other engines, PKI) as the admin, or keep it as code with OpenTofu's `vault` provider
through the [terraform addon](/addons/catalog/terraform/).

The audit log (`audit`, on by default) goes to the server's output, every request and response with secret values
hashed: `kubectl -n openbao logs openbao-0`.

## Signing in as the admin

The admin signs in with a token for the `openbao-admin` service account:

```shell
JWT=$(kubectl -n openbao create token openbao-admin)
kubectl -n openbao exec -it openbao-0 -- sh -c \
  "export BAO_TOKEN=\$(bao write -field=token auth/kubernetes/login role=admin jwt=$JWT) && bao secrets list"
```

Whoever may create tokens for that service account is an OpenBao admin, so treat that permission as you would the
key.

For the web UI, forward the port, open `http://localhost:8200`, choose the Token method, and paste the token
`bao write -field=token auth/kubernetes/login role=admin jwt=$JWT` prints. It lasts an hour.

```shell
kubectl -n openbao port-forward svc/openbao 8200:8200
```

## Writing secrets

Write each namespace's secrets under its folder, as the admin:

```shell
bao kv put secret/apps/shop/db username=shop password="$(openssl rand -base64 24)"
```

Never put a secret's value in an Application: KubeVela records what it applies. Write it here, in the UI, or with
External Secrets' push secrets.

## Reading secrets in apps

Two ways, for two kinds of app:

- **Files in the pod, no Kubernetes Secret at all**: the [`openbao/v1alpha1/agent-inject`](/addons/catalog/openbao/)
  trait. The addon's injector adds an agent to the pod, which signs in as the pod's service account and writes each
  secret to `/vault/secrets/<name>`, keeping it current. The value never lands in etcd. Its page has examples. The
  injector only sees pods made while it runs: an app deployed before it was Ready needs a restart
  (`kubectl rollout restart`).
- **A Kubernetes Secret**, for an app that reads environment variables from one: the
  [external-secrets addon](/addons/catalog/external-secrets/)'s `store` with its `openBao` provider, signing in as a
  service account of the namespace with the role `apps`, then an `external-secret` for each Secret. Keys are relative
  to the mount, so `apps/shop/db`:

  ```yaml
  apiVersion: core.oam.dev/v1beta1
  kind: Application
  metadata:
    name: shop-secrets
    namespace: shop
  spec:
    components:
      - name: shop-secrets
        type: external-secrets/v1alpha1/store
        properties:
          provider:
            openBao:
              server: http://openbao.openbao.svc:8200
              path: secret
              auth:
                kubernetes:
                  role: apps
                  serviceAccountRef:
                    name: default
      - name: shop-db
        type: external-secrets/v1alpha1/external-secret
        dependsOn: [shop-secrets]
        properties:
          store:
            name: shop-secrets
          data:
            - key: password
              remoteKey: apps/shop/db
              property: password
  ```

  One store per namespace keeps the tenancy. One ClusterSecretStore reading every folder would not, and the addon
  makes none.

## Using Vault instead

The addon never runs HashiCorp's Vault server, whose licence since 1.15 is the BSL. If you run Vault already, use
this addon for its injector alone, pointed at your Vault:

```shell
vela addon enable openbao server=false externalAddress=https://vault.example.com:8200
```

The injector is HashiCorp's own `vault-k8s` (MPL-2.0), so the trait works against Vault as it is; the agent it adds is
OpenBao's by default. To run Vault's own agent, set `agentImage` to `hashicorp/vault`, which you pull under its
licence. Make the Kubernetes sign-in and the roles on your Vault yourself.

## High availability

`highAvailability=true replicas=3` runs three servers in one raft cluster, one active and two on standby, each on a
node of its own (the chart keeps them apart), with a PodDisruptionBudget, and two injectors. All of them unseal with
the same key, and the first sets up the store.

## Upgrades

`version` is the chart's: exact, or a range within one 0.x minor at `0.30.0` or later, as each 0.x minor of the chart
is an OpenBao minor. The addon refuses a move to an older chart, since a store a newer OpenBao wrote isn't promised to
read back.

One server restarts onto the new version as soon as the chart is upgraded. Raft servers don't (the chart's
`OnDelete`), so the active one keeps serving while you replace them one at a time, standbys first, then the active
one, checking `bao status` between each:

```shell
kubectl -n openbao delete pod openbao-2
```

## Reaching OpenBao

Inside the cluster, the server is at `http://openbao.openbao.svc:8200`. It speaks plain HTTP: TLS inside the cluster
comes in a later version of the addon. To reach it from outside, set `gateway` for the chart's Gateway API HTTPRoute,
and terminate TLS at the Gateway.

`monitoring=true` adds a ServiceMonitor and the chart's alerting rules, with the metrics endpoint open without a token,
for the [prometheus addon](/addons/catalog/prometheus/).

## Chart values

`values` sets any of the chart's values directly, over what the parameters set, including the server's whole
configuration (`server.standalone.config`, or `server.ha.raft.config` with `highAvailability`). Nothing checks them,
so use it with care: the configuration the addon writes is what unseals and sets up the server. See the chart's
[values](https://github.com/openbao/openbao-helm/blob/openbao-0.30.8/charts/openbao/values.yaml) for `0.30.8`.

## Disabling

`vela addon disable openbao` is refused while an Application uses the `agent-inject` trait. Pods annotated by hand
aren't seen, so check for them first.

Disabling leaves:

- the server's volume, `data-openbao-0` (and one per server with `highAvailability`), holding every secret, sealed;
- the unseal key Secret in `openbao`, and any you made in `vela-system`;
- `vault-injector-certs` in `openbao`, the certificate the injector made for its webhook, made again on the next start;
- the `openbao` namespace.

So enabling the addon again opens the same store. Pods already running with secrets keep them; new pods start
without, since the injector is gone and its webhook doesn't block pods. To remove the data for good, delete the
claims, the key and the namespace:

```shell
kubectl -n openbao delete pvc -l app.kubernetes.io/name=openbao
kubectl -n openbao delete secret openbao-unseal vault-injector-certs
kubectl delete namespace openbao
```
