A sandbox config holds the runtime assets of one sandbox class, in versions: gVisor's `runsc`, or a microVM's kernel
and firmware. It's cluster-wide. Worker pools resolve to the config they name, or to their class's default, and atelet
fetches the assets of its default version onto each node, checking every one against its SHA-256.

The addon's chart ships `gvisor-default`, the gVisor class's default, so a gVisor pool needs nothing more. Write a
config to run microVMs, or to pin or mirror gVisor's assets: atelet reads `gs://` and `s3://` URLs through the object
store the addon sets up, so a mirror in your own bucket works offline.

Only one config of a class should be its default (`classDefault`). A version a sandbox started on stays in use until
the sandbox restarts, so leave an old version `Enabled` and change `defaultVersion` to move new sandboxes on; disable
the old one once nothing runs it. A default version that isn't listed, or is `Disabled`, is refused.

## Examples

gVisor's assets pinned to one release and mirrored into the snapshot bucket, for pools that name it with
`sandboxConfig: gvisor-pinned`. It isn't the class's default, which stays the chart's `gvisor-default`:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: gvisor-pinned
  namespace: vela-system
spec:
  components:
    - name: gvisor-pinned
      type: agent-substrate/v1alpha1/sandbox-config
      properties:
        class: gvisor
        defaultVersion: v20261102
        versions:
          - name: v20261102
            assets:
              - arch: amd64
                name: gvisor
                url: s3://agent-snapshots/gvisor/20261102.0/x86_64/gvisor.tar.zstd
                sha256: 4f1c2b8e0a6d9e3f7b5a1c0d2e4f6a8b9c1d3e5f7a9b0c2d4e6f8a0b1c3d5e7f
              - arch: arm64
                name: gvisor
                url: s3://agent-snapshots/gvisor/20261102.0/aarch64/gvisor.tar.zstd
                sha256: 9a8b7c6d5e4f3a2b1c0d9e8f7a6b5c4d3e2f1a0b9c8d7e6f5a4b3c2d1e0f9a8b
```

Use the checksums of the files you mirror; these are placeholders.
