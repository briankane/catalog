# velaux

VelaUX, the KubeVela UI, installed from its own Helm chart on the hub, in `vela-system`.

- **Needs:** KubeVela 1.12 or later, Kubernetes 1.33 or later, and the `velaux` chart published at
  https://kubevela.github.io/charts (from the VelaUX v1.12.0 release). On KubeVela 1.10 or 1.11, use the released
  velaux addon in `addons/velaux`.
- **Installs:** the chart's hub (the `velaux-server` Deployment and Service, the `kubevela-ux` ServiceAccount and its
  RBAC, the `kubevela` datastore namespace), and `velaux-admin`, the first admin, generated in a Job unless you name a
  Secret of your own.
- **Credentials:** the admin password and the database URL are read from Secrets you name, or that the addon
  generates; none is ever a parameter's value or part of the Application.
- **Access:** VelaUX impersonates each signed-in user by default. Its ServiceAccount may impersonate any user or group,
  which is cluster-admin in effect.
- **Installers:** vela (default), Flux or Argo CD.

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable velaux
kubectl get secret velaux-admin -n vela-system -o jsonpath='{.data.password}' | base64 -d
```

Upgrading from the 1.x addon takes its VelaUX over in place, with two changes to acknowledge: see
[docs/upgrading.md](docs/upgrading.md). The guide is [docs/index.md](docs/index.md).
