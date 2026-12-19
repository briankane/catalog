# spire

Installs [SPIRE](https://spiffe.io/) from the hardened `spire` chart `0.31.1` (SPIRE 1.16), so workloads get
short-lived SPIFFE identities, as X.509 certificates and JWTs, from the Workload API on their node. The addon's
`spire/v1alpha1` definitions give them out: `workload-api` mounts the Workload API in a workload, `spiffe-id` names an
identity, and `federation` trusts another trust domain.

It needs KubeVela 1.12 or later and Kubernetes 1.33 or later, and a trust domain.

## Install

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable spire trustDomain=prod.example.com
```

It installs on the hub alone by default; with several clusters named, each is its own trust domain. The datastore is
sqlite by default, or PostgreSQL through CloudNativePG or your own, its password read from a Secret by reference.

## Disable

```shell
vela addon disable spire
```

Refused while any identity or federation of the addon's own exists. The server's data goes with it unless
`keepDataOnDisable=true`; the CRDs are left behind. See the [guide](https://kubevela.io/addons/catalog/spire/guide)
for the details.
