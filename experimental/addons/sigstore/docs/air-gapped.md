---
title: Air-gapped clusters
---

Keyless checks trust Sigstore's public instance: Fulcio's certificates and Rekor's log, whose keys policy-controller
fetches from Sigstore's TUF repository at `tuf-repo-cdn.sigstore.dev` when it starts. A cluster that can't reach it
needs that trust material another way, as a `trust-root` component that an image policy names.

Checks with a public key need no trust root: only keyless ones do.

## A mirror inside your network

A TUF repository mirrored where the cluster can reach it, kept current by whatever mirrors it. The controller reads it
as it reads the public one:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: trust-roots
  namespace: vela-system
spec:
  components:
    - name: sigstore-mirror
      type: sigstore/v1alpha1/trust-root
      properties:
        source:
          mirror:
            url: https://tuf.internal.example.com
            root: '{"signed": {"_type": "root"}}'
```

`root` is the repository's initial `root.json`, which every later root must chain to: the JSON, or base64 of it.
Fetch it once from a machine with access, `curl -fsSL https://tuf-repo-cdn.sigstore.dev/1.root.json`, and check it
against Sigstore's published root before trusting it.

policy-controller `v0.15.1` can't load Sigstore's public trust root as it stands: the root now lists a log key that
isn't ECDSA, and the trust root's status says `public key 1 is not ecdsa.PublicKey`. A mirror of the public instance
waits on a later controller; a mirror of a private Sigstore whose keys are all ECDSA is what it loads.

## A repository copied in

For a cluster with no route to any mirror, `source.repository` copies the whole TUF repository into the TrustRoot, as
a gzipped tarball, base64 encoded, 512 KiB at most. Nothing refreshes it: the repository's metadata expires, so
replace it before then.

## A private Sigstore

A Fulcio, Rekor and CT log of your own, given by their keys without TUF, through `source.keys`.

## Naming the trust root

An image policy names it in `verify.keyless.trustRoot`:

```yaml
- name: internal-images
  type: sigstore/v1alpha1/image-policy
  properties:
    images:
      - registry.internal.example.com/**
    verify:
      keyless:
        issuer: https://dex.internal.example.com
        subject: ci@internal.example.com
        fulcioURL: https://fulcio.internal.example.com
        trustRoot: sigstore-mirror
```

The trust root's status says whether policy-controller loaded it. The `verify` workflow step downloads its tester from
GitHub unless `testerURL` names a mirror of policy-controller's releases.
