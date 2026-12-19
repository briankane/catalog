parameter: {
	// +usage=Version of the kubescape-operator chart, exact: the CRDs Job applies that release's CRDs. 1.40.0 or later
	// +ui:label=Chart Version
	// +ui:placeholder=1.43.0
	// +ui:optionsFrom=chart:https://kubescape.github.io/helm-charts/kubescape-operator
	version: *"1.43.0" | =~"^[0-9]+\\.[0-9]+\\.[0-9]+$"
	// +usage=The cluster's name in scan results, and to a backend. Default: the cluster's name in clusters, local on the hub
	// +ui:label=Cluster Name
	// +ui:placeholder=prod-eu
	clusterName?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$" & =~"^.{1,63}$"
	// +usage=What Kubescape scans and watches. posture checks workloads and the cluster against the frameworks; vulnerabilities scans images for CVEs, from SBOMs the node agent makes; relevancy marks the CVEs in code a container has loaded; runtimeObservability lets the node agent learn each workload's behaviour and network traffic; networkPolicies generates NetworkPolicies from that traffic. runtimeDetection, malware and continuous are off: alerts at run time (falco covers this), malware scanning on nodes, and a rescan on every change
	// +ui:label=Scanners
	// +ui:type=SwitchMap
	scanners: close({
		// +usage=Workload and cluster configuration against the frameworks
		// +ui:label=Posture
		posture: *true | bool
		// +usage=Images for known vulnerabilities
		// +ui:label=Vulnerabilities
		vulnerabilities: *true | bool
		// +usage=Each node's own configuration: kubelet, kernel, open ports
		// +ui:label=Nodes
		nodes: *true | bool
		// +usage=Mark the vulnerabilities in packages a container has loaded
		// +ui:label=Relevancy
		relevancy: *true | bool
		// +usage=The node agent learns each workload's processes, files and network traffic
		// +ui:label=Runtime Observability
		runtimeObservability: *true | bool
		// +usage=Generate a NetworkPolicy from each workload's observed traffic, for you to apply
		// +ui:label=Network Policies
		networkPolicies: *true | bool
		// +usage=Alert on behaviour outside what was learned. Needs runtimeObservability
		// +ui:label=Runtime Detection
		runtimeDetection: *false | bool
		// +usage=Scan files on the nodes for malware
		// +ui:label=Malware
		malware: *false | bool
		// +usage=Rescan a workload's posture whenever it changes, not only on the schedule
		// +ui:label=Continuous
		continuous: *false | bool
	})
	// +usage=The frameworks posture scans check against. Default: every framework the scanner has
	// +ui:label=Frameworks
	frameworks: *[] | [...("nsa" | "mitre" | "cis-v1.10.0" | "cis-eks-t1.2.0" | "cis-aks-t1.2.0" | "soc2" | "armobest" | "devopsbest" | "allcontrols")]
	// +usage=Controls to leave out of every scan, by ID
	// +ui:label=Exclude Controls
	// +ui:placeholder=C-0016
	excludeControls: *[] | [...=~"^C-[0-9]{4}$"]
	// +usage=When the scheduled scans run, as cron schedules in UTC
	// +ui:label=Schedule
	schedule: {
		// +usage=The posture scan. Default: 02:00 every day
		// +ui:label=Posture
		// +ui:type=Cron
		posture: *"0 2 * * *" | =~"^\\S+( \\S+){4}$"
		// +usage=The vulnerability scan. Default: 03:00 every day
		// +ui:label=Vulnerabilities
		// +ui:type=Cron
		vulnerabilities: *"0 3 * * *" | =~"^\\S+( \\S+){4}$"
	}
	// +usage=Scan only these namespaces. Default: every namespace but excludeNamespaces
	// +ui:label=Include Namespaces
	includeNamespaces?: [...=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"]
	// +usage=Namespaces left out of every scan. Default: kubescape and the cluster's own
	// +ui:label=Exclude Namespaces
	excludeNamespaces: *["kubescape", "kube-system", "kube-public", "kube-node-lease", "vela-system"] | [...=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"]
	// +usage=Read SecurityExceptions, which the exception component writes, so the scans leave out what they accept. Off, an exception is kept but ignored
	// +ui:label=Exceptions
	exceptions: *true | bool
	// +usage=Let the scanner and the operator read every Secret in the cluster, for the credentials of private registries, so kubevuln can pull and scan their images. Off (the default), images are scanned from the SBOMs the node agent makes from what the node already pulled, which needs no Secret
	// +ui:advanced
	// +ui:label=Registry Credentials
	registryCredentials: *false | bool
	// +usage=What reaches out of the cluster. Kubescape downloads its frameworks from GitHub and kubevuln its vulnerability database from Anchore; nothing is sent anywhere unless backend is set
	// +ui:advanced
	// +ui:label=Offline
	offline: {
		// +usage=Let the scanner and operator check daily for a newer Kubescape. Default: off
		// +ui:label=Update Check
		updateCheck: *false | bool
		// +usage=Download the frameworks from GitHub at each scan. Off, the scanner uses those built into its image
		// +ui:label=Download Frameworks
		downloadFrameworks: *true | bool
		// +usage=Run a vulnerability database in the cluster, refreshed from a mirror, for clusters that can't reach Anchore
		// +ui:label=Offline Vulnerability Database
		grypeOfflineDB: *false | bool
	}
	// +usage=A backend to send results to, such as ARMO Platform: the operator then runs the synchronizer and the node agent sends profiles there too. Its account and access key are a kubescape-backend Config, or a Secret, in vela-system, which the addon copies into kubescape without reading it. Off by default: results stay in the cluster
	// +ui:advanced
	// +ui:label=Backend
	backend?: {
		// +usage=The backend's API host, such as api.armosec.io
		// +ui:label=Server
		// +ui:placeholder=api.armosec.io
		server: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?(:[0-9]{1,5})?$"
		// +usage=The Secret in vela-system holding account and accessKey, made before or after enabling: by hand or as a kubescape-backend Config. The addon copies it into kubescape. With secretSource external-secrets, it names the Secret External Secrets keeps in kubescape instead
		// +ui:label=Credentials Secret
		// +ui:optionsFrom=configs:kubescape-backend;scope=shared
		secret: *"kubescape-backend" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		if secretSource == "external-secrets" {
			// +usage=Where the account and access key live in the store
			// +ui:label=Credentials
			credentials: {
				// +usage=The store's key holding them
				// +ui:label=Key
				// +ui:placeholder=kubescape/backend
				key: =~"."
				// +usage=The property within it holding the account ID
				// +ui:label=Account Property
				accountProperty: *"account" | =~"."
				// +usage=The property within it holding the access key
				// +ui:label=Access Key Property
				accessKeyProperty: *"accessKey" | =~"."
			}
		}
	}
	// +usage=The results storage's volume, which holds every scan's results
	// +ui:advanced
	// +ui:label=Storage
	storage: {
		// +usage=Size, such as 5Gi
		// +ui:label=Size
		// +ui:placeholder=5Gi
		size: *"5Gi" | =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		// +usage=StorageClass. Default: the cluster's default class
		// +ui:label=Storage Class
		storageClass?: string
	}
	// +usage=Serve Prometheus metrics from the scanner and the node agent, with ServiceMonitors for them, and the Prometheus exporter of scan results. Needs the Prometheus operator's CRDs (monitoring.coreos.com) on every cluster in clusters
	// +ui:advanced
	// +ui:label=Monitoring
	// +ui:requiresAddon=prometheus
	monitoring: *false | bool
	// +usage=Where the CRDs Job downloads the chart's CRDs, as this URL, then kubescape-operator- and the chart version, then the chart's paths. Default: the kubescape/helm-charts repository on GitHub. Set a mirror holding the same layout where clusters can't reach GitHub
	// +ui:advanced
	// +ui:label=CRDs URL
	// +ui:placeholder=https://raw.githubusercontent.com/kubescape/helm-charts
	crdsURL: *"https://raw.githubusercontent.com/kubescape/helm-charts" | =~"^https?://"
	// +usage=CPU and memory for each component. Default: the chart's. kubevuln, which downloads the vulnerability database and unpacks images, is the one to size first
	// +ui:section=Pods
	// +ui:label=Resources
	resources: {
		// +usage=CPU and memory for the operator
		// +ui:label=Operator
		operator?: {
			// +usage=What it is guaranteed
			// +ui:label=Requests
			requests?: {
				// +usage=CPU, in cores (0.5) or millicores (300m)
				// +ui:placeholder=50m
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:placeholder=100Mi
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
			// +usage=The most it may use
			// +ui:label=Limits
			limits?: {
				// +usage=CPU, in cores (0.5) or millicores (300m)
				// +ui:placeholder=300m
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:placeholder=300Mi
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
		}
		// +usage=CPU and memory for the posture scanner
		// +ui:label=Scanner
		kubescape?: {
			// +usage=What it is guaranteed
			// +ui:label=Requests
			requests?: {
				// +usage=CPU, in cores (0.5) or millicores (600m)
				// +ui:placeholder=250m
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:placeholder=400Mi
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
			// +usage=The most it may use
			// +ui:label=Limits
			limits?: {
				// +usage=CPU, in cores (0.5) or millicores (600m)
				// +ui:placeholder=600m
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:placeholder=1Gi
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
		}
		// +usage=CPU and memory for the vulnerability scanner
		// +ui:label=Vulnerability Scanner
		kubevuln?: {
			// +usage=What it is guaranteed
			// +ui:label=Requests
			requests?: {
				// +usage=CPU, in cores (0.5) or millicores (1500m)
				// +ui:placeholder=300m
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:placeholder=1000Mi
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
			// +usage=The most it may use
			// +ui:label=Limits
			limits?: {
				// +usage=CPU, in cores (0.5) or millicores (1500m)
				// +ui:placeholder=1500m
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:placeholder=5000Mi
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
		}
		// +usage=CPU and memory for the results storage
		// +ui:label=Storage
		storage?: {
			// +usage=What it is guaranteed
			// +ui:label=Requests
			requests?: {
				// +usage=CPU, in cores (0.5) or millicores (1500m)
				// +ui:placeholder=100m
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:placeholder=400Mi
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
			// +usage=The most it may use
			// +ui:label=Limits
			limits?: {
				// +usage=CPU, in cores (0.5) or millicores (1500m)
				// +ui:placeholder=1500m
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:placeholder=1500Mi
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
		}
		// +usage=CPU and memory for the node agent on each node
		// +ui:label=Node Agent
		nodeAgent?: {
			// +usage=What it is guaranteed
			// +ui:label=Requests
			requests?: {
				// +usage=CPU, in cores (0.5) or millicores (500m)
				// +ui:placeholder=100m
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:placeholder=180Mi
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
				// +ui:placeholder=1400Mi
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
		}
	}
	// +usage=Taints the operator, scanners and storage tolerate. The node agent tolerates every taint, so it runs on every node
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
	// +usage=Run the operator, scanners and storage only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Where the operator, scanners and storage may run, by node labels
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
	// +usage=PriorityClass for the operator, scanners and storage. The node agent keeps the chart's own, above them, so it schedules on every node
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull every Kubescape image from instead of quay.io, such as a mirror, each keeping its path under it
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets in kubescape holding the credentials to pull Kubescape's images
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Pull Secrets
	imagePullSecrets?: [...string]
	// +usage=Clusters to install Kubescape on, each scanned on its own. Default: the hub alone
	// +ui:label=Clusters
	// +ui:optionsFrom=clusters
	clusters?: [...string]

	// --- shared secret source parameters: synced from hack/addon-secret-source/parameter.cue, do not edit ---
// +usage=Where the addon's credentials come from: config, a Secret named beside each credential that you make before or after enabling, by hand or as a Config in VelaUX or with vela config create (the default), or external-secrets, synced from a secret store by External Secrets. external-secrets needs the external-secrets addon 1.0.0 or later, and the store on every cluster this addon installs to
// +ui:section=Credentials
// +ui:label=Secret Source
// +ui:optionLabel=config:Secret or Config
// +ui:optionLabel=external-secrets:External Secrets
secretSource: *"config" | "external-secrets"
if secretSource == "external-secrets" {
	// +usage=The store the credentials come from. Each one's remote key is set beside the credential it replaces
	// +ui:section=Credentials
	// +ui:label=Secret Store
	secretStore: {
		// +usage=The store's name
		// +ui:label=Name
		// +ui:placeholder=platform
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=ClusterSecretStore, or a SecretStore in the namespace the credentials go to
		// +ui:label=Kind
		kind: *"ClusterSecretStore" | "SecretStore"
		// +usage=How often External Secrets reads the store again, as a duration such as 1h or 15m. A rotated credential reaches the addon's Secret at the next read
		// +ui:label=Refresh Interval
		refreshInterval: *"1h" | =~"^([0-9]+(\\.[0-9]+)?(ms|s|m|h))+$"
	}
}
	// --- end shared secret source parameters ---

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
		// +usage=ConfigMaps in vela-system holding migrations of your own, labelled addons.oam.dev/migrations-for: kubescape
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
