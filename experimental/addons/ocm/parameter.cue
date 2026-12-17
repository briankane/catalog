parameter: {
	// +usage=Install an OCM hub (cluster-manager) on this cluster. Leave it off to use the hub already running here, with the clusters already joined to it; it's refused while one runs, and on, the addon refuses to start without one
	// +ui:label=Install a Hub
	hubInstall: *false | bool
	// +usage=cluster-manager chart version, exact, with hubInstall. OCM 1.4 or later
	// +ui:advanced
	// +ui:showWhen=hubInstall
	// +ui:label=Cluster Manager Chart Version
	// +ui:placeholder=1.4.0
	// +ui:optionsFrom=chart:https://open-cluster-management.io/helm-charts/cluster-manager
	hubVersion: *"1.4.0" | =~"^[0-9]+\\.[0-9]+\\.[0-9]+$"
	// +usage=managed-serviceaccount chart version, exact. It mints each cluster's short-lived token
	// +ui:advanced
	// +ui:label=Managed ServiceAccount Chart Version
	// +ui:placeholder=0.12.0
	managedServiceAccountVersion: *"0.12.0" | =~"^[0-9]+\\.[0-9]+\\.[0-9]+$"
	// +usage=cluster-proxy chart version, exact, 0.13.0 or later. It carries KubeVela's traffic to each cluster through a tunnel the cluster opens
	// +ui:advanced
	// +ui:label=Cluster Proxy Chart Version
	// +ui:placeholder=0.13.0
	// +ui:optionsFrom=chart:https://open-cluster-management.io/helm-charts/cluster-proxy
	version: *"0.13.0" | =~"^[0-9]+\\.[0-9]+\\.[0-9]+$"
	// +usage=Namespace the managed-serviceaccount and cluster-proxy controllers, the proxy server and the bridge's Placement run in. Default: open-cluster-management-addon
	// +ui:advanced
	// +ui:label=Namespace
	// +ui:placeholder=open-cluster-management-addon
	namespace: *"open-cluster-management-addon" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"

	// +usage=Which OCM clusters KubeVela registers. Each one chosen is registered as it joins or is chosen, and deregistered when it leaves OCM or the choice. Default: every cluster in the global cluster set
	// +ui:label=Clusters
	placement: {
		// +usage=Cluster sets to choose from. Default: global, which holds every cluster
		// +ui:label=Cluster Sets
		clusterSets: *["global"] | [string, ...string]
		// +usage=Choose only clusters with all of these labels
		// +ui:label=Cluster Labels
		labels?: [string]: string
	}

	// +usage=How KubeVela reaches and acts on each registered cluster
	// +ui:label=Bridge
	bridge: {
		// +usage=Confirms KubeVela runs with authentication.enabled=true, which the bridge needs: without it every request reaches a cluster as KubeVela's own, and the tenants below map nothing
		// +ui:label=KubeVela Runs With Authentication
		kubevelaAuthentication: *false | bool
		// +usage=KubeVela's controller ServiceAccount in vela-system, which reaches each cluster for discovery alone. Default: kubevela-vela-core, for the release named kubevela
		// +ui:advanced
		// +ui:label=KubeVela ServiceAccount
		kubevelaServiceAccount: *"kubevela-vela-core" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=This hub's name on the clusters. Every identity KubeVela acts as there starts kubevela:hub:, then this name, so two hubs sharing a cluster stay apart. Default: hub
		// +ui:label=Hub Name
		hubName: *"hub" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,40}$"
		// +usage=How long each cluster's token lasts. OCM mints a new one when a fifth of it is left. From 10m to 24h. Default: 1h
		// +ui:label=Token Lifetime
		tokenValidity: *"1h" | =~"^([0-9]+h)?([0-9]+m)?$"
		// +usage=ClusterProxy reaches each cluster through the tunnel its cluster-proxy agent opens to this hub, so a cluster's API needn't be reachable from here. Direct dials the API address the cluster joined OCM with
		// +ui:label=Endpoint
		// +ui:optionLabel=ClusterProxy:Through cluster-proxy's tunnel
		// +ui:optionLabel=Direct:The cluster's API address
		endpoint: *"ClusterProxy" | "Direct"
		// +usage=Who on this hub may act on the clusters, and as what. Each tenant becomes a user on every cluster, kubevela:hub:, the hub name, a colon and the tenant name (kubevela:hub:hub:team-a), bound to its role in its namespaces there. A request matching no tenant can do nothing on a cluster
		// +ui:label=Tenants
		// +ui:rowKey=name
		tenants?: [...{
			// +usage=The tenant's name, in the identity it acts as on the clusters
			// +ui:label=Name
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,40}$"
			// +usage=Hub users who act as this tenant
			// +ui:label=Users
			users?: [...string]
			// +usage=Hub groups whose members act as this tenant
			// +ui:label=Groups
			groups?: [...string]
			// +usage=Namespaces on this hub whose ServiceAccounts act as this tenant, such as the namespaces its Applications run in
			// +ui:label=ServiceAccount Namespaces
			serviceAccountNamespaces?: [...=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"]
			// +usage=Namespaces on each cluster the tenant may use, made there if missing. Never kube-system, kube-public, kube-node-lease, default or OCM's own
			// +ui:label=Cluster Namespaces
			namespaces: [=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$", ...=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"]
			// +usage=What the tenant may do in them: Kubernetes' edit, admin or view. Default: edit
			// +ui:label=Role
			role: *"edit" | "admin" | "view"
		}]
	}

	// +usage=Lock the cluster-proxy agent on each cluster to its tunnel: it may reach only these address ranges, such as this hub's API server and the cluster's own. Pushed once, with the bridge's RBAC. Default: no lock
	// +ui:advanced
	// +ui:label=Agent Egress
	agentEgressCIDRs?: [...=~"^[0-9.]+/[0-9]+$"]
	// +usage=How often the bridge controller looks for clusters to register or deregister, in seconds. Default: 15
	// +ui:advanced
	// +ui:label=Bridge Interval
	interval: *15 | int & >=5 & <=600

	// +usage=Hub replicas of each controller and of the proxy server. Default: 1
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=Registry to pull OCM's images from, such as a mirror of quay.io/open-cluster-management
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	imageRegistry?: string
	// +usage=Image for the bridge controller, which needs bash, kubectl and jq. Default: alpine/k8s, pinned
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Bridge Image
	bridgeImage: *"alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5" | string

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
}
