parameter: {
	// +usage=Longhorn version, as its chart repository lists it, exact or a range within one minor such as ~1.13.1. 1.13 needs Kubernetes 1.34 or later; ~1.12.2 runs on 1.33. 1.12.2 is the oldest, as Longhorn's live upgrade of V2 volumes to 1.13 starts from it. A range upgrades Longhorn whenever a newer chart in it is published, hence the exact default. Longhorn moves one minor at a time and never back, so the addon refuses a skipped minor or a downgrade
	// +ui:label=Longhorn Version
	// +ui:placeholder=1.13.1
	// +ui:optionsFrom=chart:https://charts.longhorn.io/longhorn
	version: *"1.13.1" | string
	// +usage=Clusters to install Longhorn on. Default: the hub alone. Longhorn runs privileged pods on every node of each, with access to the nodes' disks. The crate's definitions are installed on the hub either way, for the storage Applications that target each cluster
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Let disabling the addon uninstall Longhorn, which deletes every Longhorn volume and its data. Refused while any Longhorn volume exists, naming them, and so is the disable itself while this is off. Default: false
	// +ui:label=Allow Uninstall
	allowUninstall: *false | bool
	// +usage=Copies Longhorn keeps of a volume made without a StorageClass, such as from its UI. Each storage-class component sets its own. Default: 3
	// +ui:label=Default Replicas
	replicaCount: *3 | int & >=1 & <=20
	// +usage=Directory on each node Longhorn keeps volume data in, on an ext4 or XFS filesystem. Default: /var/lib/longhorn/
	// +ui:advanced
	// +ui:label=Data Path
	// +ui:placeholder=/var/lib/longhorn/
	dataPath: *"/var/lib/longhorn/" | =~"^/"
	// +usage=Store data only on nodes labelled node.longhorn.io/create-default-disk=true, for clusters where only some nodes have the disks. Default: every node
	// +ui:advanced
	// +ui:label=Only Labelled Nodes Store Data
	createDefaultDiskLabeledNodes: *false | bool
	// +usage=The default backup target, where backups go unless a storage class or recurring job names another. More targets come from the backup-target component
	// +ui:label=Backup Target
	backupTarget?: {
		// +usage=Where backups go: s3://bucket@region/path, nfs://server:/path, cifs://server/share or azblob://container@core.windows.net/path
		// +ui:label=URL
		// +ui:placeholder=s3://backups@us-east-1/longhorn
		url: =~"^(s3|nfs|cifs|azblob)://.+"
		// +usage=Secret in longhorn-system with the target's credentials, which you make: for S3, the keys AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY and, for a store other than AWS, AWS_ENDPOINTS. The addon never holds the keys themselves
		// +ui:label=Credential Secret
		// +ui:placeholder=longhorn-backup-credentials
		credentialSecret?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		// +usage=Seconds between Longhorn's checks of the target for new backups; 0 stops them. Default: 300
		// +ui:label=Poll Interval
		pollInterval?: int & >=0
	}
	// +usage=Turn on the V2 data engine (SPDK), alongside V1. Every node then needs Linux 6.7 or later, the vfio_pci, uio_pci_generic and nvme_tcp modules, 2 GiB of hugepages and one CPU core Longhorn keeps busy polling. On arm64 with NVMe disks and more than one SPDK core, I/O can hang (longhorn#13243). Not proven by this addon's tests. Default: false
	// +ui:advanced
	// +ui:label=V2 Data Engine
	v2DataEngine: *false | bool
	// +usage=Let the CSI controller read every Secret in the cluster, which Longhorn grants by default for StorageClasses that name provisioner-side Secrets. Off, encrypted volumes read their key on the node only, which is all the storage-class component writes. Longhorn 1.12 has no such switch: its CSI controller always runs with Longhorn's own account, which reads Secrets. Default: false
	// +ui:advanced
	// +ui:label=CSI Controller Secret Access
	csiControllerSecretAccess: *false | bool
	// +usage=Make a ServiceMonitor for Longhorn's managers. Needs the Prometheus operator's CRDs (monitoring.coreos.com) on every cluster in clusters
	// +ui:advanced
	// +ui:label=Monitoring
	monitoring: *false | bool
	// +usage=The kubelet's root directory, where it is not /var/lib/kubelet, such as /var/lib/k0s/kubelet on k0s
	// +ui:advanced
	// +ui:label=Kubelet Root Directory
	// +ui:placeholder=/var/lib/kubelet
	kubeletRootDir?: =~"^/"
	// +usage=Longhorn's UI, which has no sign-in of its own: anyone who reaches it can delete every volume. Default: reached only by kubectl port-forward
	// +ui:label=UI
	ui: {
		// +usage=UI pods. Default: 2
		// +ui:advanced
		// +ui:label=Replicas
		replicas: *2 | int & >=0
		// +usage=Publish the UI through an Ingress. Refused without a sign-in in front of it: a basic-auth Secret, or an oauth2-proxy
		// +ui:label=Ingress
		ingress?: {
			// +usage=Host name the UI answers on
			// +ui:label=Host
			// +ui:placeholder=longhorn.example.com
			host: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			// +usage=The ingress controller, which decides how the sign-in is wired: traefik (k3s's own) through a Middleware the addon makes, or nginx (ingress-nginx) through its annotations. Default: traefik
			// +ui:label=Controller
			// +ui:optionLabel=traefik:Traefik
			// +ui:optionLabel=nginx:ingress-nginx
			controller: *"traefik" | "nginx"
			// +usage=IngressClass to use. Default: the cluster's default class
			// +ui:label=Ingress Class
			className?: string
			// +usage=Secret in longhorn-system with the TLS certificate for the host. Without it the UI and the sign-in go over plain HTTP
			// +ui:label=TLS Secret
			tlsSecret?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			// +usage=The sign-in in front of the UI: exactly one of basicAuthSecret and oauth2Proxy
			// +ui:label=Sign-in
			auth?: {
				// +usage=Secret in longhorn-system with htpasswd lines, which you make: key users for traefik, key auth for ingress-nginx
				// +ui:label=Basic Auth Secret
				// +ui:placeholder=longhorn-ui-users
				basicAuthSecret?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
				// +usage=An oauth2-proxy that signs users in
				// +ui:label=OAuth2 Proxy
				oauth2Proxy?: {
					// +usage=URL the ingress controller asks whether a request is signed in, such as http://oauth2-proxy.auth.svc/oauth2/auth
					// +ui:label=Auth URL
					// +ui:placeholder=http://oauth2-proxy.auth.svc/oauth2/auth
					url: =~"^https?://.+"
					// +usage=Where ingress-nginx sends a user who isn't signed in, such as https://auth.example.com/oauth2/start?rd=$escaped_request_uri. Traefik's forwardAuth takes the proxy's own redirect
					// +ui:label=Sign-in URL
					signinURL?: =~"^https?://.+"
				}
			}
		}
	}
	// +usage=CPU and memory for each Longhorn manager pod, one per node. Default: none set
	// +ui:section=Pods
	// +ui:label=Manager Resources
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
			// +ui:placeholder=256Mi
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most it may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=1
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=1Gi
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Taints Longhorn's pods tolerate, its managers, UI and driver deployer and the instance managers and CSI pods Longhorn starts itself. Set them before any volume exists: Longhorn restarts its system pods to change them, which detaches every volume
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
	}]
	// +usage=Run Longhorn only on nodes with these labels, its own pods and those it starts. Volumes can only attach on those nodes
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=PriorityClass for Longhorn's pods. Default: longhorn-critical, which the chart makes
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull every Longhorn image from instead of docker.io, such as a mirror: longhornio/... keep their paths under it
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: =~"^[^/\\s]+(/[^\\s]*)?$"
	// +usage=Secret in longhorn-system holding the credentials to pull Longhorn's images, used by its own pods and those it starts
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Pull Secret
	imagePullSecret?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"

	// --- shared install parameters: synced from hack/addon-install/parameter.cue, do not edit ---
// +usage=Install the chart. Set false for the definitions alone, beside a tool you already run another way
// +ui:advanced
// +ui:section=Install
// +ui:label=Install the Chart
chartInstall: *true | bool
// +usage=What installs the chart: flux (a HelmRelease, the default; needs the fluxcd addon 4.0.0 or later, Flux 2.3 or later) or argo (an Argo CD Application; needs the argocd addon 1.0.0 or later running Argo CD 3.3 or later, which the addon checks). Not vela: Longhorn uninstalls through a pre-delete hook Job, which the vela installer never runs, and without it Longhorn's admission webhooks outlive it and refuse every PVC and Node update in the cluster. Changing it on a running Longhorn hands the release to the new installer in place
// +ui:advanced
// +ui:section=Install
// +ui:label=Install With
installWith: *"flux" | "argo"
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
		// +usage=ConfigMaps in vela-system holding migrations of your own, labelled addons.oam.dev/migrations-for: longhorn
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
