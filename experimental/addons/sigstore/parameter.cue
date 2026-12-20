parameter: {
	// +usage=policy-controller Helm chart version, from the sigstore/helm-charts repository, exact: the CRDs Job applies the CRDs of the controller paired with it. This addon runs controller v0.15.1 on chart 0.10.8 (the chart's own image is v0.13.1, which predates cosign v3 signatures and the public TUF root's delegations), paired by digest; a chart version it hasn't paired is refused. The next pairing comes with a new version of this addon
	// +ui:label=policy-controller Chart Version
	// +ui:placeholder=0.10.8
	// +ui:optionsFrom=chart:https://sigstore.github.io/helm-charts/policy-controller
	version: *"0.10.8" | string
	// +usage=Which namespaces have their pods checked: allNamespaces, every namespace but the system ones and those in excludeNamespaces (the default), so image policies decide by image and label; labelledNamespaces, only namespaces labelled policy.sigstore.dev/include=true. Either way kube-system, kube-public, kube-node-lease, vela-system and cosign-system are never checked, and a namespace labelled policy.sigstore.dev/exclude is skipped
	// +ui:label=Scope
	// +ui:optionLabel=allNamespaces:Every namespace but the system ones
	// +ui:optionLabel=labelledNamespaces:Namespaces labelled policy.sigstore.dev/include=true
	scope: *"allNamespaces" | "labelledNamespaces"
	// +usage=More namespaces whose pods are never checked, beside the system ones, which can't be removed
	// +ui:label=Exclude Namespaces
	excludeNamespaces?: [...=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"]
	// +usage=What happens to an image no image policy names: allow admits it unchecked (the default), so only images some policy names are verified; warn admits it with a warning; deny refuses it, so every image in scope needs a policy
	// +ui:label=Images No Policy Names
	// +ui:optionLabel=allow:Admit
	// +ui:optionLabel=warn:Admit with a warning
	// +ui:optionLabel=deny:Refuse
	noMatch: *"allow" | "warn" | "deny"
	// +usage=What happens to a pod in scope when the webhook can't answer: Fail refuses it (the default), so nothing unverified starts, and pods in scope can't start while no webhook pod runs; Ignore admits it unchecked, so the check never blocks and never guarantees. The system namespaces are never in scope either way
	// +ui:label=Failure Policy
	// +ui:optionLabel=Fail:Refuse the pod
	// +ui:optionLabel=Ignore:Admit it unchecked
	failurePolicy: *"Fail" | "Ignore"
	// +usage=Webhook replicas. Default: 2, so one can restart while the other answers
	// +ui:label=Replicas
	replicas: *2 | int & >=1 & <=10
	// +usage=Keep at least one webhook pod through node drains (a PodDisruptionBudget) and spread them across nodes. Needs 2 replicas or more; turn it off to run 1
	// +ui:label=High Availability
	highAvailability: *true | bool
	// +usage=Seconds the API server waits for the webhook before applying the failure policy, 1 to 30. Default: 10
	// +ui:advanced
	// +ui:label=Timeout Seconds
	timeoutSeconds: *10 | int & >=1 & <=30
	// +usage=A private registry's CA, so the webhook can read signatures from it: a ConfigMap in cosign-system and the key holding the CA in PEM
	// +ui:advanced
	// +ui:label=Registry CA
	registryCA?: {
		// +usage=The ConfigMap's name
		// +ui:label=ConfigMap
		// +ui:placeholder=registry-ca
		name: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
		// +usage=The key holding the CA. Default: ca.crt
		// +ui:label=Key
		key: *"ca.crt" | =~"^[-._a-zA-Z0-9]+$"
	}
	// +usage=Install the application policy sigstore-require-signed-images, which an Application lists to have every component's pods checked against an image policy. Needs KubeVela's EnableApplicationScopedPolicies feature gate
	// +ui:label=Require Signed Images Policy
	appPolicy: *false | bool
	// +usage=Serve the webhook's Prometheus metrics with a ServiceMonitor. Needs the Prometheus operator's CRDs (monitoring.coreos.com) on every cluster in clusters
	// +ui:advanced
	// +ui:label=Monitoring
	// +ui:requiresAddon=prometheus
	monitoring: *false | bool
	// +usage=Where the CRDs Job downloads the ClusterImagePolicy and TrustRoot CRDs from, laid out as the policy-controller repository is (v0.15.1/config/300-clusterimagepolicy.yaml under it). Default: GitHub
	// +ui:advanced
	// +ui:label=CRDs URL
	// +ui:placeholder=https://raw.githubusercontent.com/sigstore/policy-controller
	crdsURL: *"https://raw.githubusercontent.com/sigstore/policy-controller" | =~"^https?://[^\\s]+[^/\\s]$"
	// +usage=Clusters to install policy-controller on, each its own webhook. Default: the hub alone. Image policies go to the clusters of the Application that holds them
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=CPU and memory for each webhook pod. Default: the chart's, 100m and 128Mi requested, 200m and 512Mi at most
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What it is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=100m
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=128Mi
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most it may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=500m
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=512Mi
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Taints the webhook pods tolerate
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Tolerations
	tolerations?: [...{
		// +usage=Taint key; leave empty with operator Exists to tolerate every taint
		key?: string
		// +usage=Equal matches the taint's value; Exists matches any value
		operator: *"Equal" | "Exists"
		// +usage=Taint value, with operator Equal
		value?: string
		// +usage=Taint effect to tolerate; leave empty for every effect
		effect?: "NoSchedule" | "PreferNoSchedule" | "NoExecute"
		// +usage=With effect NoExecute, how long the pod stays on a node after the taint appears
		// +ui:label=Toleration Seconds
		tolerationSeconds?: int
	}]
	// +usage=Run the webhook only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Where the webhook pods may run, by node labels. Default: the chart's, spread across nodes where it can
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Affinity
	affinity?: {
		// +usage=Node affinity
		// +ui:label=Node Affinity
		nodeAffinity?: {
			// +usage=Rules a node must match
			// +ui:label=Required
			requiredDuringSchedulingIgnoredDuringExecution?: nodeSelectorTerms: [...{
				// +usage=Label rules, all of which must match
				// +ui:label=Match Expressions
				matchExpressions?: [...{
					// +usage=Node label key
					key: string
					// +usage=How the label is compared
					operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
					// +usage=Values for In, NotIn, Gt and Lt
					values?: [...string]
				}]
			}]
			// +usage=Rules a node should match, by weight
			// +ui:label=Preferred
			preferredDuringSchedulingIgnoredDuringExecution?: [...{
				// +usage=Weight, 1 to 100
				weight: int & >=1 & <=100
				// +usage=The rule
				preference: matchExpressions?: [...{
					// +usage=Node label key
					key: string
					// +usage=How the label is compared
					operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
					// +usage=Values for In, NotIn, Gt and Lt
					values?: [...string]
				}]
			}]
		}
	}
	// +usage=PriorityClass for the webhook pods, such as system-cluster-critical: with failurePolicy Fail, pods in scope can't start while no webhook pod runs
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull the policy-controller image from instead of ghcr.io, such as a mirror, keeping its path under it: registry.example.com/sigstore/policy-controller/policy-controller, by the same digest
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets in cosign-system holding the credentials to pull the policy-controller image
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Pull Secrets
	imagePullSecrets?: [...string]

	// --- shared install parameters: synced from hack/addon-install/parameter.cue, do not edit ---
// +usage=Install the chart. Set false for the definitions alone, beside a tool you already run another way
// +ui:advanced
// +ui:section=Install
// +ui:label=Install the Chart
chartInstall: *true | bool
// +usage=What installs the chart: vela (the built-in helmchart component, the default), flux (a HelmRelease; needs the fluxcd addon 4.0.0 or later, Flux 2.3 or later) or argo (an Argo CD Application; needs the argocd addon 1.0.0 or later, Argo CD 3.1 or later). Changing it on a running addon hands the release to the new installer in place: the one being left lets go first, so nothing is deleted or restarted
// +ui:advanced
// +ui:section=Install
// +ui:label=Install With
installWith: *"vela" | "flux" | "argo"
// +usage=Helm release to install or take over, if not the addon's own name. Upgrading from an addon that installed through the fluxcd addon, name its release after its namespace and the addon, joined by a hyphen, such as cert-manager-cert-manager for cert-manager in its default namespace. Refused on an addon that installs more than one chart, whose releases keep their charts' names
// +ui:advanced
// +ui:section=Install
// +ui:label=Release Name
releaseName?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$" & =~"^.{1,53}$"
// +usage=Install the chart from a mirror of its repository
// +ui:advanced
// +ui:section=Install
// +ui:label=Chart Override
chart?: {
	// +usage=Chart repository to install from instead of the chart's own, such as a mirror
	// +ui:label=Repository URL
	// +ui:placeholder=https://charts.example.com/mirror
	repoURL?: string
}
// +usage=Free-form override of the chart's values, applied over what the parameters above set. On an addon that installs more than one chart, keyed by chart name. Nothing checks them, so use it at your own risk
// +ui:hidden
// +ui:label=Overrides
values?: {...}
	// --- end shared install parameters ---

	// --- migrations: generated by hack/addon-migrate/sync.sh from migrations/, do not edit ---
	// +usage=What an upgrade does about what an earlier version left behind. Its checks always run; its migrations, which change things, only when enabled
	// +ui:advanced
	// +ui:section=Upgrade
	// +ui:label=Migrations
	migration: {
		// +usage=Run the migrations an upgrade needs, such as taking over a release an earlier version installed
		// +ui:label=Run Migrations
		enabled: *false | bool
		// +usage=ConfigMaps in vela-system holding migrations of your own, labelled addons.oam.dev/migrations-for: sigstore
		// +ui:label=Your Migrations
		// +ui:advanced
		attach?: [...string]
		// +usage=Image that runs the migrations and guards, such as a mirror's copy of ghcr.io/kubevela/addon-migrate
		// +ui:label=Image
		// +ui:advanced
		image?: string
	}
	// A field after migration, so the end marker below is no field's trailing comment, which joins its help.
	_migrationEnd: true
	// --- end migrations ---
}
