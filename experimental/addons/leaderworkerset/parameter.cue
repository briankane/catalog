parameter: {
	// +usage=LeaderWorkerSet version, exact, 1.0.0 or later within the minors this addon knows (1.0, 1.1). The chart is in an OCI registry, pulled by its tag (v1.1.0), and the CRDs come from the same release, so every installer takes an exact version
	// +ui:label=Version
	// +ui:placeholder=1.1.0
	version: *"1.1.0" | string
	// +usage=Clusters to install LeaderWorkerSet on. Default: the hub alone. The crate's definitions are installed on the hub either way, for the Applications that target each cluster
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Replicas of the LeaderWorkerSet controller. One reconciles at a time; every replica serves the webhooks, which refuse LeaderWorkerSets and their pods while none is ready
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=Keep the controller available through node drains, with a PodDisruptionBudget. Needs replicas of 2 or more
	// +ui:label=High Availability
	highAvailability: *false | bool
	// +usage=Expose the controller's metrics to Prometheus with a ServiceMonitor. Needs the Prometheus operator's CRDs (monitoring.coreos.com)
	// +ui:label=Monitoring
	// +ui:requiresAddon=prometheus
	monitoring: *false | bool
	// +usage=Protect the labels and annotations LeaderWorkerSet manages with a ValidatingAdmissionPolicy, so only its controller and Kubernetes' own controllers write them. From LeaderWorkerSet 1.1. It trusts the controller manager's per-controller service accounts (--use-service-account-credentials=true, the default on kubeadm, k3s and the managed clouds); where the controller manager shares one identity, LeaderWorkerSet's pods are refused, so turn it off there
	// +ui:advanced
	// +ui:label=Metadata Protection
	metadataProtection: *true | bool
	// +usage=Have cert-manager issue the webhook and metrics certificates, rather than LeaderWorkerSet rotating its own. Needs cert-manager running, such as the cert-manager addon
	// +ui:advanced
	// +ui:label=cert-manager Certificates
	certManager: *false | bool
	// +usage=LeaderWorkerSet's alpha feature gates, on or off: WorkloadAwareScheduling (pod groups through Kubernetes' Workload API) and AutoComputeDomain (an NVIDIA ComputeDomain per group, with the RBAC it needs). Default: both off
	// +ui:advanced
	// +ui:label=Feature Gates
	// +ui:type=SwitchMap
	featureGates?: {
		// +ui:label=Workload-Aware Scheduling
		WorkloadAwareScheduling?: bool
		// +ui:label=Auto Compute Domain
		AutoComputeDomain?: bool
		[string]: bool
	}
	// +usage=A gang scheduler LeaderWorkerSet makes pod groups for, so each group's pods start together or not at all: none, or volcano, which needs Volcano running, such as from the volcano addon. Default: none
	// +ui:advanced
	// +ui:label=Gang Scheduler
	// +ui:optionLabel=none:None
	// +ui:optionLabel=volcano:Volcano
	gangScheduler: *"none" | "volcano"
	// +usage=CPU and memory for the LeaderWorkerSet controller. Default: the chart's, 1 CPU and 1Gi requested
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: close({
		// +usage=What it is guaranteed
		// +ui:label=Requests
		requests?: close({
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=1
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=1Gi
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		})
		// +usage=The most it may use
		// +ui:label=Limits
		limits?: close({
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=500m
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=512Mi
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		})
	})
	// +usage=Taints the LeaderWorkerSet controller tolerates, so it can run on nodes kept for it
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
	// +usage=Run the controller only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=PriorityClass for the controller
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull the controller image from instead of registry.k8s.io, such as a mirror: lws/lws keeps its path under it
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets in lws-system holding the credentials to pull the controller image
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Pull Secrets
	imagePullSecrets?: [...string]
	// +usage=Where the CRDs Job downloads LeaderWorkerSet's CRDs from: a mirror of https://raw.githubusercontent.com/kubernetes-sigs/lws, holding each release tag (v1.1.0) with charts/lws/crds/ under it
	// +ui:advanced
	// +ui:section=Install
	// +ui:label=CRDs URL
	// +ui:placeholder=https://raw.githubusercontent.com/kubernetes-sigs/lws
	crdsURL: *"https://raw.githubusercontent.com/kubernetes-sigs/lws" | string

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
		// +usage=ConfigMaps in vela-system holding migrations of your own, labelled addons.oam.dev/migrations-for: leaderworkerset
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
