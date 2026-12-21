# cloudshell

VelaUX's Cloud Shell: a terminal in the browser with the vela CLI and kubectl, run by cloudtty's operator in
`vela-system` on the hub, as the VelaUX user who opened it.

- **Needs:** KubeVela 1.12 or later, Kubernetes 1.33 or later, and VelaUX. On KubeVela 1.10 or 1.11, use the released
  cloudshell addon in `addons/cloudshell`.
- **Installs:** cloudtty's chart 0.5.0 (the operator and its job template), with the `CloudShell` CRD from a Job of
  its own, kept on disable.
- **Access:** the operator's ClusterRole grants `*` on `*/*`: its ServiceAccount is cluster-admin in all but name.
  Each terminal acts as its own user. VelaUX keeps each user's kubeconfig in a ConfigMap in `vela-system` until it
  moves to cloudtty 0.6's Secrets.
- **Terminal:** `oamdev/cloudshell:v1.12.0`, or `terminalImage`.
- **Installers:** vela (default), Flux or Argo CD.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable cloudshell
```

Upgrading from 0.0.x takes the operator over in place, with every CloudShell kept. The guide is
[docs/index.md](docs/index.md).
