# falco

[Falco](https://falco.org) watches what every container on a node does and raises an alert when it matches a rule,
such as a shell in a container or a read of `/etc/shadow`. This addon runs Falco through the
[Falco Operator](https://github.com/falcosecurity/falco-operator), with
[Falcosidekick](https://github.com/falcosecurity/falcosidekick) to count and send on the alerts, each tagged with the
Application and component whose pod raised it.

It needs KubeVela 1.12 or later and Kubernetes 1.33 or later.

## Install

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable falco
```

This installs the `falco-operator` chart (0.4.0) and the `falcosidekick` chart (0.14.3) into `falco`, on every
cluster, after a Job applies the operator's CRDs, then a Falco on every node with the `modern_ebpf` driver and Falco's
stable rules. `installWith=flux` or `installWith=argo` installs the charts with Flux or Argo CD instead;
`chartInstall=false` installs the definitions alone.

## Use

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
spec:
  components:
    - name: web
      type: webservice
      properties:
        image: nginx:1.27
      traits:
        - type: falco/v1alpha1/exception
          properties:
            rules: [Read sensitive file untrusted]
  workflow:
    steps:
      - name: deploy
        type: deploy
        properties:
          policies: []
      - name: soak
        type: falco/v1alpha1/runtime-check
        properties:
          window: 10m
```

The guide, with alerts, your own rules, holding a rollout on alerts, moving from Falco's classic chart and what
disabling leaves, is in [docs/index.md](docs/index.md), published at https://kubevela.io/addons/catalog/falco/guide.

## Disable

```shell
vela addon disable falco
```

The operator's CRDs, the UI's login Secret and the namespace stay behind; the guide lists how to clear them.
