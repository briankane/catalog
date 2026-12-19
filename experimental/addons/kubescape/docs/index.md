---
title: Kubescape
---

The kubescape addon installs the [Kubescape](https://kubescape.io/) operator, a CNCF incubating project, from its
[`kubescape-operator` chart](https://github.com/kubescape/helm-charts). Kubescape scans the cluster and its workloads
against security frameworks (NSA-CISA, MITRE ATT&CK, the CIS benchmarks), scans each workload's images for known
vulnerabilities, and, through a node agent on every node, learns what each container actually loads, so the
vulnerabilities in code that runs stand out from the rest.

The results are Kubernetes objects in each workload's own namespace, served by Kubescape's storage through an
aggregated API, so whoever can view a namespace can read its scans with `kubectl`, and nothing leaves the cluster unless
a backend is set.

The definitions are the `v1alpha1` API line of the `kubescape` crate, so an Application names each one in full, as
`kubescape/v1alpha1/exception`; the installed definition is `kubescape-v1alpha1-exception`. See
[Type rules](/docs/platform-engineers/crate/crate-install#type-rules) for how a crate's definitions are named. Each has
its own reference page, linked from the [addon's overview](/addons/catalog/kubescape/).

| Definition | Type | What it does |
| --- | --- | --- |
| `kubescape/v1alpha1/exception` | Component | Accepts posture findings or vulnerabilities for the Application's own workloads, with a reason and an expiry |
| `kubescape/v1alpha1/findings` | Source | The latest scans of another Application's component, for a component to wait for or refuse |

## Install

The addon is in the catalog's experimental registry, which the first command below adds:

```shell
vela addon registry add experimental --type helm --endpoint=https://kubevela.github.io/catalog/experimental/
vela addon enable kubescape
```

This installs the `kubescape-operator` chart `1.43.0`, released as `kubescape` in the `kubescape` namespace, which the
addon makes at the `privileged` Pod Security level the node agent needs. Check it's running:

```shell
vela status addon-kubescape -n vela-system
```

The addon needs KubeVela 1.12 or later and Kubernetes 1.33 or later. `version` takes an exact release of the chart from
1.40.0 on, of a minor the addon knows the CRDs of: the chart keeps some of its CRDs in `crds/`, which Helm never
upgrades, so a Job applies that release's copies first. A minor the addon doesn't know comes with a new version of the
addon.

### What it scans

`scanners` switches each part on or off. On by default:

| Scanner | What it does |
| --- | --- |
| `posture` | Checks workloads and the cluster against the frameworks, every day at `schedule.posture` |
| `vulnerabilities` | Scans each workload's images for CVEs, every day at `schedule.vulnerabilities` and when a workload changes |
| `nodes` | Each node's own configuration: kubelet, kernel, open ports |
| `relevancy` | Marks the vulnerabilities in packages a container has loaded |
| `runtimeObservability` | The node agent learns each workload's processes, files and network traffic |
| `networkPolicies` | A NetworkPolicy generated from each workload's observed traffic, for you to apply |

Off by default, since each one alerts or rescans all the time and costs the nodes accordingly: `runtimeDetection`
(alerts on behaviour outside what was learned, and needs `runtimeObservability`), `malware`, and `continuous` (rescans
a workload's posture whenever it changes).

`frameworks` narrows what posture scans check against, `excludeControls` leaves controls out by ID, and
`includeNamespaces` or `excludeNamespaces` pick what's scanned. `kubescape`, `vela-system` and the cluster's own
namespaces are left out by default.

The node agent needs eBPF and fanotify on the node. Where it can't run, such as k3d on Docker Desktop, posture and
vulnerability scans still work, from the scanners' own reads and image pulls; relevancy, runtime observability and the
generated NetworkPolicies don't.

### What it keeps off

Some of Kubescape's features change the cluster on their own, behind KubeVela's back, so the addon keeps them off and
refuses `values` that turn them on:

- the in-cluster upgrader (`capabilities.autoUpgrading`), which upgrades the Helm release itself;
- remediation and workload management (`capabilities.remediation`, `manageWorkloads`), which give the operator write
  access to workloads;
- the sandbox features.

The certificates for the storage's APIService and the admission webhook are made at run time by an init container, so
no CA key is in the Application; `certificates.strategy` is refused in `values`.

### Private registries

With `registryCredentials=true`, the scanner and the operator may read every Secret in the cluster, to find the pull
credentials of private registries so kubevuln can pull their images. It is off by default, and private images are then
scanned from the SBOMs the node agent makes. Turn it on only where reading every Secret is acceptable for a scanner.

### Offline

Kubescape downloads its frameworks from GitHub at each scan, and kubevuln its vulnerability database from Anchore. The
daily check for a newer Kubescape is off. `offline.downloadFrameworks=false` uses the frameworks built into the scanner's
image; `offline.grypeOfflineDB=true` runs the vulnerability database in the cluster, refreshed from a mirror, for
clusters that can't reach Anchore. `crdsURL` points the CRDs Job at a mirror of the chart repository.

### A backend

By default results stay in the cluster. To send them to a backend such as ARMO Platform, set `backend.server` and give
its account and access key as a `kubescape-backend` Config in `vela-system`:

```shell
vela config create kubescape-backend -t kubescape-backend -n vela-system account=<account> accessKey=<access key>
vela addon enable kubescape backend.server=api.armosec.io
```

The addon copies that Secret into `kubescape` with a short Job, which may read that one Secret by name and nothing else,
so the key never passes through KubeVela: neither the addon's Application nor its ResourceTracker holds it, and `values`
that would (`account`, `accessKey`, a registry password) are refused. The Config can be made before or after enabling;
the addon waits for it. With `secretSource=external-secrets`, External Secrets keeps the Secret in `kubescape` instead,
from `backend.credentials.key` in `secretStore`.

### Clusters

By default the addon installs on the hub alone. `clusters` names others, each scanned under its own name (`clusterName`
on one cluster), one cluster at a time, each checked before its deploy. More than one cluster needs `installWith=vela`,
which sets the name per cluster.

### CRDs

The chart's CRDs stay when the addon is disabled, with every SecurityException in them. Delete them by hand only once
you won't enable the addon again:

```shell
kubectl get crd -o name | grep -E 'kubescape\.(io|cloud)$' | xargs kubectl delete
```

### The checks

Two Jobs run on each cluster on every install, upgrade and parameter change, from the `ghcr.io/kubevela/addon-migrate`
image (`migration.image` names a mirror's copy). They read, and never write.

- Before anything is applied, a check refuses a cluster where Kubescape the addon didn't install already runs: two
  operators would fight over the storage's APIService. A plain `helm install` named `kubescape` in `kubescape` is taken
  over in place. See [Already running Kubescape?](#already-running-kubescape).
- After the deploy, a check waits until the storage is ready and its APIService available, since nothing can read the
  results before then.

A check that refuses keeps retrying, so the addon waits, unhealthy, until what it found is put right.
`vela status addon-kubescape -n vela-system` names the check that's waiting, and its Job's log says why.

### Parameters

Every parameter, with its default, is on the addon's [Parameters](/addons/catalog/kubescape/parameters) page. Some to
know:

- `exceptions=false` has Kubescape ignore SecurityExceptions, so the `exception` component's are kept but have no
  effect.
- `storage` sizes the results volume; `monitoring=true` adds ServiceMonitors and the Prometheus exporter of scan
  results.
- `resources`, `tolerations`, `nodeSelector`, `affinity` and `priorityClassName` place the operator, scanners and
  storage; the chart's Linux node selector stays.
- `values` is merged over the chart's values, winning over the parameters. It is checked for credentials it would put
  in the Application and for the features above.

## Reading the results

Each workload's latest scans are in its namespace, named after its kind and name. Anyone who can view the namespace
can read them: the addon adds a ClusterRole that the built-in `view` role aggregates, covering these two summaries and
nothing else.

```shell
kubectl -n shop get workloadconfigurationscansummaries
kubectl -n shop get workloadconfigurationscansummary deployment-web -o jsonpath='{.spec.severities}'
kubectl -n shop get vulnerabilitymanifestsummaries
```

The `findings` source gives the same counts to a component of another Application, so a promotion can wait for a clean
scan, or a gate refuse a bad one. See its [reference page](/addons/catalog/kubescape/definitions/kubescape-v1alpha1-findings).

## Accepting findings

A finding the team has decided to live with is accepted with the `exception` component, in the Application whose
workloads it covers, with a reason and, ideally, an expiry:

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
        image: nginx:1.27.3
    - name: web-accepted
      type: kubescape/v1alpha1/exception
      properties:
        reason: The web tier needs a writable root for its cache, isolated by its NetworkPolicy
        expiresAt: "2027-06-30T00:00:00Z"
        components: [web]
        posture:
          - control: C-0017
```

The component writes a SecurityException in the Application's namespace, for that Application's own workloads only,
and the next scan leaves the control out. Its author is the Application, so the results say who accepted what.

## Disabling

```shell
vela addon disable kubescape
```

`vela addon disable` refuses while an Application uses the definitions. A ClusterSecurityException, which applies
across the cluster, holds the disable too: KubeVela keeps the addon's Application deleting, with nothing removed, and
its status names the exception. Delete it, and the disable finishes on its own.

The `kubescape` namespace goes with the addon, and with it the results and their volume. The CRDs stay.

## Already running Kubescape?

See [Already running Kubescape?](/addons/catalog/kubescape/already-running) for how the addon takes on an install it
didn't make.
