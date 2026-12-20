parameter: {
	// +usage=Dragonfly Helm chart version, from dragonflyoss.github.io/helm-charts (1.11.3 runs Dragonfly 2.5.5 and its client 1.5.16), exact or a range within one major such as ^1.11.3. A range upgrades Dragonfly whenever a newer chart in it is published, hence the exact default. 1.11.0 is the oldest this addon supports
	// +ui:label=Dragonfly Chart Version
	// +ui:placeholder=1.11.3
	// +ui:optionsFrom=chart:https://dragonflyoss.github.io/helm-charts/dragonfly
	version: *"1.11.3" | string
	// +usage=managed (the default) runs the manager too: the console, the open API that preheats images and files, and the crate's preheat step and trait, on a PostgreSQL cluster from the cloudnative-pg addon and a Valkey from the valkey addon, both enabled with it. p2p runs the peer network alone: a scheduler, seed peers and a client on each node, with no database, no console and no preheat. A managed install can't go back to p2p without disabling it
	// +ui:label=Mode
	// +ui:optionLabel=managed:Managed: console and preheat
	// +ui:optionLabel=p2p:Peer to peer only
	mode: *"managed" | "p2p"
	// +usage=Clusters to install Dragonfly on, each its own independent peer network and manager. Default: the hub alone
	// +ui:label=Clusters
	// +ui:optionsFrom=clusters
	clusters?: [...string]
	// +usage=The registries whose pulls go through Dragonfly: containerd sends each one's pulls to the client on the node first, and straight to the registry if the client can't serve them. Default: docker.io, ghcr.io, registry.k8s.io and quay.io
	// +ui:label=Registries
	// +ui:placeholder=docker.io
	registries: *["docker.io", "ghcr.io", "registry.k8s.io", "quay.io"] | [...=~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?(:[0-9]+)?$"]
	// +usage=Send every registry's pulls through Dragonfly, not only those in registries, with a catch-all _default entry
	// +ui:advanced
	// +ui:label=All Registries
	allRegistries: *false | bool
	// +usage=How the nodes' pulls reach Dragonfly. containerd (the default): an init container of the client writes a hosts.toml for each registry under the directory containerd's config.toml names as its registry config_path, which containerd reads at each pull, so no restart. none: the peer network alone, with each node's runtime pointed at the client on 127.0.0.1:4001 by hand, such as k3s's registries.yaml
	// +ui:label=Node Runtime
	// +ui:optionLabel=containerd:containerd, configured by the addon
	// +ui:optionLabel=none:None, configured by hand
	runtime: *"containerd" | "none"
	// +usage=Path of containerd's config.toml on the nodes. Default: /etc/containerd/config.toml. k3s and RKE2 keep it at /var/lib/rancher/k3s/agent/etc/containerd/config.toml and /var/lib/rancher/rke2/agent/etc/containerd/config.toml
	// +ui:label=containerd Config
	// +ui:placeholder=/etc/containerd/config.toml
	// +ui:showWhen=runtime == "containerd"
	containerdConfig: *"/etc/containerd/config.toml" | =~"^/([-._a-zA-Z0-9]+/)*[-._a-zA-Z0-9]+\\.toml$"
	// +usage=Let the client's init containers set containerd's registry config_path, and restart containerd through systemd on the node, where config.toml has none. Off (the default), such a node is left as it is: its client stays in its init container, whose log says why, and its pulls go to the registries as before. A restart stops every container's runtime on the node for a moment
	// +ui:advanced
	// +ui:label=Restart the Runtime
	// +ui:showWhen=runtime == "containerd"
	restartRuntime: *false | bool
	// +usage=The scheduler, which tells each peer which others hold the pieces it wants
	// +ui:label=Scheduler
	scheduler: {
		// +usage=Scheduler replicas. Default: 1; 3 for high availability
		// +ui:label=Replicas
		replicas: *1 | int & >=1 & <=9
	}
	// +usage=Seed peers, which fetch from the registry first and hold what they fetched for the other peers
	// +ui:label=Seed Peers
	seedPeers: {
		// +usage=Seed peer replicas. Default: 1
		// +ui:label=Replicas
		replicas: *1 | int & >=1 & <=9
		// +usage=Size of each seed peer's cache volume, such as 20Gi. Default: 20Gi
		// +ui:label=Cache Size
		// +ui:type=Memory
		cacheSize: *"20Gi" | =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		// +usage=StorageClass of the cache volumes. Default: the cluster's default class
		// +ui:label=Storage Class
		storageClass?: string
		// +usage=CPU and memory for each seed peer. Default: 500m and 1Gi requested, at most 4 CPUs and 8Gi; the chart asks for 8 CPUs and 16Gi, for seed peers serving a large cluster
		// +ui:advanced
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
	}
	// +usage=When the client on each node clears its cache, as a percentage of its disk
	// +ui:advanced
	// +ui:label=Client Cache
	clientCache: {
		// +usage=Disk use above which the client starts deleting what it cached. Default: 90
		// +ui:label=High Water Mark
		diskHighPercent: *90 | int & >=1 & <=100
		// +usage=Disk use the client deletes down to. Default: 70
		// +ui:label=Low Water Mark
		diskLowPercent: *70 | int & >=1 & <=100
	}
	if mode == "managed" {
		// +usage=The manager and what it keeps its state in. Every password is generated into a Secret and read by reference: none passes through the addon
		// +ui:label=Manager
		managed: {
			// +usage=Manager replicas. Default: 1
			// +ui:label=Replicas
			replicas: *1 | int & >=1 & <=5
			// +usage=The manager's PostgreSQL cluster, dragonfly-db in dragonfly-system, run by CloudNativePG, with a database named manager owned by dragonfly. Its password stays in the Secret dragonfly-db-app CloudNativePG writes
			// +ui:label=Database
			database: {
				// +usage=PostgreSQL instances: one primary, the rest streaming replicas. Default: 1
				// +ui:label=Instances
				instances: *1 | int & >=1 & <=9
				// +usage=Volume size of each instance, such as 5Gi. Default: 5Gi
				// +ui:label=Size
				// +ui:type=Memory
				size: *"5Gi" | =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
				// +usage=StorageClass of the instances' volumes. Default: the cluster's default class
				// +ui:label=Storage Class
				storageClass?: string
			}
			// +usage=The manager's cache and job queue, a standalone Valkey named dragonfly-cache, run by valkey-operator, with no volumes and a generated password
			// +ui:label=Cache
			cache: {
				// +usage=The namespace the Valkey runs in, one valkey-operator works in. Default: valkey, the valkey addon's own
				// +ui:label=Namespace
				// +ui:placeholder=valkey
				namespace: *"valkey" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			}
		}
		// +usage=The console's root account. Its password comes from a Secret in dragonfly-system, read once when the manager first starts and kept in its database after that
		// +ui:label=Console
		console: {
			// +usage=A Secret you made in dragonfly-system holding the root password, 8 to 20 characters. Default: one generated into dragonfly-console, key password: kubectl -n dragonfly-system get secret dragonfly-console -o jsonpath='{.data.password}' | base64 -d
			// +ui:label=Root Password Secret
			rootPasswordSecret?: {
				// +usage=The Secret's name
				// +ui:label=Name
				// +ui:placeholder=dragonfly-root
				name: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
				// +usage=The key holding the password. Default: password
				// +ui:label=Key
				key: *"password" | =~"^[-._a-zA-Z0-9]+$"
			}
		}
	}
	// +usage=ServiceMonitors and PrometheusRules for the scheduler, the seed peers, the clients and the manager. Needs the Prometheus operator's CRDs (monitoring.coreos.com) on every cluster in clusters
	// +ui:advanced
	// +ui:label=Monitoring
	// +ui:requiresAddon=prometheus
	monitoring: *false | bool
	// +usage=CPU and memory for the client on each node, dfdaemon, the one pod Dragonfly runs everywhere. Default: the chart's, 250m and 512Mi requested, at most 4 CPUs and 8Gi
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
	// +usage=Taints the scheduler, the seed peers and the manager tolerate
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
	// +usage=Taints the client tolerates. It must run on every node whose pulls go through Dragonfly, so tolerate any taint those nodes carry
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Tolerations
	nodeTolerations?: [...{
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
	// +usage=Run the scheduler, the seed peers and the manager only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Where the scheduler, the seed peers and the manager may run, by node labels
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
	// +usage=PriorityClass for every Dragonfly pod. Default: none
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string

	// +usage=Registry to pull every Dragonfly image from instead of docker.io, such as a mirror, each keeping its path under it
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: =~"^[^/\\s]+(/[^/\\s]+)*/?$"
	// +usage=Secrets in dragonfly-system holding the credentials to pull Dragonfly's images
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
		// +usage=ConfigMaps in vela-system holding migrations of your own, labelled addons.oam.dev/migrations-for: dragonfly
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
