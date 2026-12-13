The step enables, upgrades or disables a KubeVela addon by running `vela addon` in a Job in `vela-system`, and passes
once the Job succeeds. The Job is tried three times before the step fails, and a failure's log is the step's.

It runs as KubeVela's own ServiceAccount, `kubevela-vela-core`, by default, which can enable any addon; name a
narrower one in `serviceAccountName` where runs shouldn't. Use the vela CLI image of the KubeVela on the cluster: an
older CLI can't read an addon written for a newer KubeVela.

## Example

Enable fluxcd at a known version, with a parameter:

```yaml
apiVersion: core.oam.dev/v1alpha1
kind: WorkflowRun
metadata:
  name: enable-fluxcd
  namespace: vela-system
spec:
  workflowSpec:
    steps:
      - name: enable
        type: addon-operation
        properties:
          addonName: fluxcd
          operation: enable
          args:
            - --version=4.0.0
            - onlyHelmComponents=true
```

The Job runs `vela addon enable fluxcd --version=4.0.0 onlyHelmComponents=true`.
