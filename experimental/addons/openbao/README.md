# openbao (experimental)

Installs [OpenBao](https://openbao.org), the open source fork of Vault, from the project's chart at
`https://openbao.github.io/openbao-helm`, into the `openbao` namespace, on the hub, or the clusters `clusters` names.
The server unseals itself from a key it keeps in a Secret, never in an Application, and sets itself up at first start:
Kubernetes sign-in, a key-value store at `secret/`, a role that lets each namespace's pods read only that namespace's
folder, and an admin role for the `openbao-admin` service account. Nobody is handed a root token or unseal keys.

It's in the catalog's experimental registry, which the first line adds.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable openbao                          # OpenBao 2.7.3 on chart 0.30.8, one server, key generated
vela addon enable openbao unseal=shamir            # sealed until you run bao operator init and unseal by hand
vela addon enable openbao highAvailability=true replicas=3   # three raft servers, a node each
vela addon enable openbao server=false externalAddress=https://vault.example.com:8200   # the injector alone, for a Vault you run
vela addon enable openbao installWith=flux         # through a Flux HelmRelease; needs the fluxcd addon 4.0.0 or later
```

| Definition | Type | What it is |
| --- | --- | --- |
| `openbao/v1alpha1/agent-inject` | Trait | Writes secrets into a workload's pods as files under `/vault/secrets`, through the injector's agent |

The trait is the `v1alpha1` API line of the `openbao` crate, so an Application names it in full, as
`type: openbao/v1alpha1/agent-inject`.

Needs KubeVela 1.12 or later and Kubernetes 1.33 or later. The unseal key is `openbao-unseal`, made in `vela-system`
before enabling (`kubectl create secret generic openbao-unseal -n vela-system --from-literal=key=$(openssl rand -hex 32)`)
or generated in `openbao`: back it up, as the data can't be read without it. Anyone who can read it and the server's
volume can read every secret, so keep it somewhere you trust, or take it from a KMS-backed store with
`secretSource=external-secrets`. The server speaks plain HTTP inside the cluster. `version` is the chart's, exact or a
range within one 0.x minor at `0.30.0` or later. Disabling the addon leaves the server's volume, the unseal key and the
`openbao` namespace, so enabling it again opens the same store.

See [docs/index.md](docs/index.md) for the guide.
