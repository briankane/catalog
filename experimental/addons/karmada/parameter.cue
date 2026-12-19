parameter: {
	// +usage=Karmada version, exact, such as 1.19.2: the tag of the operator's and the control plane's images, and of the CRDs the addon applies. Karmada 1.17, 1.18 and 1.19 are supported; an upgrade moves one minor at a time
	// +ui:label=Karmada Version
	// +ui:placeholder=1.19.2
	version: *"1.19.2" | =~"^[0-9]+\\.[0-9]+\\.[0-9]+$"
	// +usage=The Karmada control plane the addon runs on the hub: an API server with its own etcd, Karmada's controllers, scheduler and webhook
	// +ui:label=Control Plane
	controlPlane: {
		// +usage=Run a control plane. Set false for the operator alone, with a Karmada resource the platform team writes, which then gets no registrar, guardrails or KubeVela registration
		// +ui:advanced
		// +ui:label=Enabled
		enabled: *true | bool
		// +usage=The control plane's name: the Karmada resource's, and the KubeVela cluster Applications target to deliver through Karmada
		// +ui:label=Name
		// +ui:placeholder=karmada
		name: *"karmada" | =~"^[a-z]([-a-z0-9]{0,30}[a-z0-9])?$"
		// +usage=Where the control plane keeps its state
		// +ui:label=Etcd
		etcd: {
			// +usage=pvc keeps etcd on a PersistentVolumeClaim, which disabling the addon leaves. emptyDir is for tests only: one etcd restart loses every member, policy and Work
			// +ui:label=Storage
			// +ui:optionLabel=pvc:A PersistentVolumeClaim, kept on disable
			// +ui:optionLabel=emptyDir:emptyDir, for tests only
			storage: *"pvc" | "emptyDir"
			// +usage=Size of each etcd member's claim
			// +ui:label=Size
			// +ui:showWhen=storage=pvc
			// +ui:type=Memory
			size: *"8Gi" | =~"^[0-9]+([KMGTPE]i)$"
			// +usage=StorageClass of the claims. Default: the cluster's default class
			// +ui:label=Storage Class
			// +ui:showWhen=storage=pvc
			// +ui:optionsFrom=storageClasses
			storageClass?: string
			// +usage=Etcd members: 1, or 3 to survive one being lost
			// +ui:advanced
			// +ui:label=Replicas
			replicas: *1 | 3
		}
		// +usage=Replicas of the API server, the controller managers, the scheduler and the webhook
		// +ui:advanced
		// +ui:label=Replicas
		replicas: *1 | int & >=1 & <=5
		// +usage=How member clusters reach the control plane's API server. ClusterIP reaches only pods on the hub; members elsewhere need NodePort or LoadBalancer, and the host they reach it at
		// +ui:label=Expose
		expose: {
			// +usage=The API server Service's type
			// +ui:label=Type
			// +ui:optionLabel=ClusterIP:ClusterIP, the hub only
			// +ui:optionLabel=NodePort:NodePort, at a node's address
			// +ui:optionLabel=LoadBalancer:LoadBalancer
			type: *"ClusterIP" | "NodePort" | "LoadBalancer"
			// +usage=The name or address members reach the API server at, which its certificate then names: a node's address for NodePort, the load balancer's for LoadBalancer
			// +ui:label=Host
			// +ui:placeholder=karmada.example.com
			// +ui:showWhen=type!=ClusterIP
			host?: =~"^[a-zA-Z0-9]([-.a-zA-Z0-9]*[a-zA-Z0-9])?$"
		}
		// +usage=Cluster failover: when a member stays unhealthy, Karmada moves every workload placed on it to other members. Off upstream too, since it moves a whole cluster's workloads at once; the propagation trait's failover moves one application's
		// +ui:advanced
		// +ui:label=Cluster Failover
		clusterFailover: *false | bool
	}
	// +usage=Propagate KubeVela Applications through Karmada to members that run KubeVela: copies the hub's Application CRD into the control plane. Karmada reads their health and status through the resource interpreter the addon ships
	// +ui:advanced
	// +ui:label=Propagate Applications
	propagateApplications: *false | bool
	// +usage=How long a member's agent certificate lasts, from 10m to 720h. The agent renews it when a fifth is left; an agent down longer than this needs a fresh join token from the hub
	// +ui:label=Agent Certificate TTL
	// +ui:placeholder=24h
	agentCertificateTTL: *"24h" | =~"^[0-9]+(m|h)$"
	// +usage=How long KubeVela's token for the control plane lasts, from 10m to 24h. The registrar mints the next when four fifths have passed
	// +ui:advanced
	// +ui:label=KubeVela Token TTL
	// +ui:placeholder=1h
	kubevelaTokenTTL: *"1h" | =~"^[0-9]+(m|h)$"
	// +usage=CPU and memory for the Karmada operator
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
	// +usage=Taints the operator, the control plane and the registrar tolerate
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
	// +usage=Run the operator and the registrar only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=PriorityClass for the operator, the control plane and the registrar
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull Karmada's images from instead of docker.io and registry.k8s.io, such as a mirror, the paths kept under it
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets in karmada-system holding the credentials to pull the operator's image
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
		// +usage=ConfigMaps in vela-system holding migrations of your own, labelled addons.oam.dev/migrations-for: karmada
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
