parameter: {
	// +usage=Rook version, as the rook-ceph chart repository lists it (v1.21.5), exact or a range within Rook 1.21 such as ~v1.21.5. The ceph-csi-drivers chart Rook tests with that minor comes with it. A range upgrades Rook whenever a newer chart in it is published, hence the exact default. Rook 1.22 comes with a new version of this addon. Ceph's own version is the cluster component's cephImage
	// +ui:label=Rook Version
	// +ui:placeholder=v1.21.5
	// +ui:optionsFrom=chart:https://charts.rook.io/release/rook-ceph
	version: *"v1.21.5" | string
	// +usage=Clusters to install Rook on. Default: the hub alone. The crate's definitions are installed on the hub either way, for the storage Applications that target each cluster
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Which Ceph CSI drivers to run: block volumes (rbd), shared filesystems (cephfs) and NFS exports (nfs)
	// +ui:label=CSI Drivers
	drivers: {
		// +usage=Block volumes from a block pool, ReadWriteOnce, through the kernel's rbd module or rbd-nbd
		// +ui:label=Block (RBD)
		rbd: *true | bool
		// +usage=Shared ReadWriteMany volumes from a filesystem, through the kernel's ceph module or ceph-fuse
		// +ui:label=Filesystem (CephFS)
		cephfs: *true | bool
		// +usage=Volumes exported over NFS by a CephNFS gateway. Experimental upstream
		// +ui:advanced
		// +ui:label=NFS
		nfs: *false | bool
	}
	// +usage=Let the drivers take and restore VolumeSnapshots, which the block pool and filesystem components make a VolumeSnapshotClass for. Needs a snapshot controller on each cluster: the snapshot-controller addon, unless snapshotController is existing
	// +ui:label=Snapshots
	snapshots: *true | bool
	// +usage=Where the snapshot controller comes from: addon enables the snapshot-controller addon on the same clusters first; existing uses the one the cluster already runs (RKE2, a cloud's add-on, OpenShift), whose CRDs must be there
	// +ui:label=Snapshot Controller
	// +ui:showWhen=snapshots
	// +ui:optionLabel=addon:The snapshot-controller addon
	// +ui:optionLabel=existing:One the cluster already runs
	snapshotController: *"addon" | "existing"
	// +usage=Let Rook use loop devices as OSDs. For test clusters only, such as k3d or kind with a loop device on the host: a loop device's file sits on another disk, so Ceph's data is only as safe as that disk
	// +ui:advanced
	// +ui:label=Allow Loop Devices
	allowLoopDevices: *false | bool
	// +usage=Run Rook's discovery DaemonSet, which finds disks added to the nodes while it runs. Only the cluster component's allDevices storage takes disks it finds: named devices and device sets need none
	// +ui:advanced
	// +ui:label=Discovery Daemon
	discoveryDaemon: *false | bool
	// +usage=Let Rook make ServiceMonitors and PrometheusRules for each Ceph cluster, through the cluster component's monitoring. Needs the Prometheus operator's CRDs (monitoring.coreos.com) on every cluster in clusters
	// +ui:advanced
	// +ui:label=Monitoring
	monitoring: *false | bool
	// +usage=Taints the CSI node plugins tolerate, so pods on tainted nodes can mount Ceph volumes. Without them a pod on such a node can't start
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Plugin Tolerations
	nodePluginTolerations?: [...{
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
	// +usage=CPU and memory for the Rook operator. Default: requests of 200m and 128Mi, and a memory limit of 512Mi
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
	// +usage=Taints the Rook operator tolerates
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
	// +usage=Run the Rook operator only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=PriorityClass for the Rook operator
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull the operator images from instead of docker.io and quay.io, such as a mirror: rook/ceph and cephcsi/ceph-csi-operator keep their paths under it. The CSI drivers' images are set through values (the rook-ceph chart's csi images), and Ceph's by the cluster component's cephImage
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets in rook-ceph holding the credentials to pull Rook's and Ceph's images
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
		// +usage=ConfigMaps in vela-system holding migrations of your own, labelled addons.oam.dev/migrations-for: rook-ceph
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
