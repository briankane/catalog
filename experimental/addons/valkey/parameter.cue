parameter: {
	// +usage=valkey-operator chart version, exact, at 0.5.4 or later: the chart, and the operator release whose CRDs the addon applies, carry the same number. A range is refused on every installer, since the CRDs come from one release. Each 0.x minor can break, so a later minor comes with a later version of this addon. Valkey's own version is the cluster component's version
	// +ui:label=Operator Chart Version
	// +ui:placeholder=0.5.4
	// +ui:optionsFrom=chart:https://hyperspike.github.io/valkey-operator/valkey-operator
	version: *"0.5.4" | string
	// +usage=Namespaces the operator runs Valkey clusters in, each through a Role of its own, so it reads Secrets there and nowhere else. The addon makes valkey itself when it is listed; every other namespace must exist first. ["*"] runs clusters in every namespace through a ClusterRole, which lets the operator read every Secret in the cluster, and gives it the nodes' zones for placing replicas
	// +ui:label=Namespaces
	// +ui:placeholder=valkey
	namespaces: *["valkey"] | [...=~"^([a-z0-9]([-a-z0-9]*[a-z0-9])?|\\*)$"] & [_, ...]
	// +usage=Clusters to install the operator on. Default: the hub only. The crate's definitions are installed on the hub either way
	// +ui:label=Clusters
	// +ui:optionsFrom=clusters
	clusters?: [...string]
	// +usage=Replicas of the operator. One leads and the rest stand by. Default: 1
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=A ServiceMonitor and alerts (a PrometheusRule) for the operator's own metrics. Needs the Prometheus operator's CRDs on every cluster in clusters. Each cluster component turns on the metrics of its Valkey itself
	// +ui:label=Monitoring
	// +ui:requiresAddon=prometheus
	monitoring: *false | bool
	// +usage=Where the CRDs Job downloads the operator's CRDs, as this URL, then /v and the version, then config/crd/bases/. Default: the operator's repository on GitHub. Set a mirror holding the same layout where clusters can't reach GitHub
	// +ui:advanced
	// +ui:section=Install
	// +ui:label=CRDs URL
	// +ui:placeholder=https://raw.githubusercontent.com/hyperspike/valkey-operator
	crdsURL: *"https://raw.githubusercontent.com/hyperspike/valkey-operator" | =~"^https?://"
	// +usage=CPU and memory for the operator. Default: requests of 10m and 64Mi, limits of 500m and 128Mi
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What it is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=10m
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=64Mi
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
			// +ui:placeholder=128Mi
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Run the operator only on nodes with these labels. Each cluster component places its own pods
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints the operator tolerates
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
	// +usage=Registry to pull the operator's images from in place of ghcr.io, such as a mirror's registry.example.com. Each keeps its path under it, such as hyperspike/valkey-operator. It also prefixes the metrics sidecar the operator adds to each Valkey; each cluster component takes its own for the Valkey server
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: =~"^[^/\\s]+(/[^/\\s]+)*/?$"
	// +usage=Names of Secrets in valkey-system to pull the operator's image with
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
		// +usage=ConfigMaps in vela-system holding migrations of your own, labelled addons.oam.dev/migrations-for: valkey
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
