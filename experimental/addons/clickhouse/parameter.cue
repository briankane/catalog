parameter: {
	// +usage=ClickStack chart version, exact, at 3.9.0 or later
	// +ui:label=Version
	// +ui:placeholder=3.9.0
	// +ui:optionsFrom=chart:https://clickhouse.github.io/ClickStack-helm-charts/clickstack
	version: *"3.9.0" | string
	// +usage=ClickStack operators chart version (the ClickHouse and MongoDB operators), exact
	// +ui:label=Operators Version
	// +ui:advanced
	// +ui:optionsFrom=chart:https://clickhouse.github.io/ClickStack-helm-charts/clickstack-operators
	operatorsVersion: *"1.1.1" | string

	// +usage=Install ClickStack, for the platform's logs. Set false for ClickHouse's operator alone, for Applications' own clusters
	// +ui:label=ClickStack
	logs: *true | bool

	// +usage=How long ClickHouse keeps logs, traces and metrics: hours or days, such as 720h or 30d. A change applies to the tables already there too
	// +ui:label=Retention
	retention: *"720h" | =~"^[1-9][0-9]*[hd]$"

	// +usage=The address people open HyperDX at, for its links and sign-in. Leave it for a port-forward to port 3000
	// +ui:label=HyperDX Address
	frontendURL: *"http://localhost:3000" | string

	// +usage=A HyperDX view per team, keyed by the namespace whose logs it shows. Each team's view reads ClickHouse as a user of its own, limited by a row policy to logs from that namespace
	// +ui:label=Team Views
	teamViews: [=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"]: {
		// +usage=The address the team opens its view at. Leave it for a port-forward to port 3000
		// +ui:label=Address
		frontendURL: *"http://localhost:3000" | string
	}

	// +usage=The Secret in vela-system holding ClickStack's passwords and its owner's sign-in: keys api-key, clickhouse-password (the collector's, and the vector addon's clickhouse sink's), clickhouse-app-password, mongodb-password, owner-email and owner-password. Made with random passwords when missing
	// +ui:advanced
	// +ui:section=Credentials
	// +ui:label=Credentials Secret
	credentialsSecret: *"clickstack-credentials" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	// +usage=The owner's email, for credentials made by the addon. Signs in to the platform's HyperDX with the owner-password key
	// +ui:advanced
	// +ui:section=Credentials
	// +ui:label=Owner Email
	ownerEmail: *"owner@clickstack.local" | =~"^[^@ ]+@[^@ ]+$"

	// +usage=ClickHouse's size
	// +ui:advanced
	// +ui:section=ClickHouse
	// +ui:label=ClickHouse
	clickhouse: {
		// +usage=CPU it asks for
		// +ui:type=CPU
		// +ui:label=CPU
		cpu: *"500m" | string
		// +usage=Memory it asks for, and its limit
		// +ui:type=Memory
		// +ui:label=Memory
		memory: *"2Gi" | string
		// +usage=Its data volume
		// +ui:label=Storage
		storage: *"10Gi" | string
		// +usage=Keeper's data volume
		// +ui:label=Keeper Storage
		keeperStorage: *"5Gi" | string
	}

	// +usage=Namespace the vector addon's relay runs in, the only one beside ClickStack's own that may send to its collector and ClickHouse
	// +ui:advanced
	// +ui:label=Vector Namespace
	vectorNamespace: *"vector" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"

	// +usage=Ignored since 2.0.0. 1.x named its Application with it
	// +ui:hidden
	name?: string
	// +usage=Ignored since 2.0.0. 1.x set the Altinity operator's metrics Service type with it
	// +ui:hidden
	serviceType?: string
	// +usage=Ignored since 2.0.0. 1.x installed a Grafana dashboard for the Altinity operator with it
	// +ui:hidden
	grafanaDashbord?: bool

	// --- shared install parameters: synced from hack/addon-install/parameter.cue, do not edit ---
// +usage=Install the chart. Set false for the definitions alone, beside a tool you already run another way
// +ui:advanced
// +ui:section=Install
// +ui:label=Install the Chart
chartInstall: *true | bool
// +usage=What installs the chart: vela (the built-in helmchart component, the default), flux (a HelmRelease; needs the fluxcd addon 4.0.0 or later, Flux 2.3 or later) or argo (an Argo CD Application; needs the argocd addon 1.0.0 or later, Argo CD 3.1 or later). Changing it on a running addon reinstalls the chart, keeping its CRDs and custom resources; argo to vela is refused, as Helm won't take over what Argo CD applied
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
}
