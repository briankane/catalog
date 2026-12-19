import (
	"regexp"
	"strconv"
)

cluster: {
	type:        "component"
	alias:       "Ceph Cluster"
	description: "A Ceph cluster that Rook runs in rook-ceph, with its mons, managers and an OSD on each disk it is given. Rook keeps the data when the component goes, unless wipeOnDelete says otherwise, and refuses to delete the cluster while its pools, filesystems, object stores or volumes exist."
	attributes: {
		workload: {
			definition: {
				apiVersion: "ceph.rook.io/v1"
				kind:       "CephCluster"
			}
			type: "cephclusters.ceph.rook.io"
		}
		status: {
			healthPolicy: #"""
				$s: *context.output.status | {}
				$c: *$s.ceph | {}
				$health: *$c.health | ""
				isHealth: (*$s.phase | "") == "Ready" && ($health == "HEALTH_OK" || $health == "HEALTH_WARN")
				"""#
			customStatus: #"""
				import "list"

				$o: *context.output | {}
				$s: *$o.status | {}
				$c: *$s.ceph | {}
				$det: *$c.details | {}
				$monv: *$c.versions.mon | {}
				$osdv: *$c.versions.osd | {}
				$health: *$c.health | ""
				$conds: *$s.conditions | []
				// Rook sets DeletionIsBlocked only while deleting, saying what still depends on the cluster.
				$blocked: [for c in $conds if c.type == "DeletionIsBlocked" if c.status == "True" if c.message != _|_ {c.message}]
				$deleting: (*$o.metadata.deletionTimestamp | "") != "" || (*$s.phase | "") == "Deleting"
				// Ceph's health checks, worst first, as "<check>: <message>".
				$checks: [for k, v in $det {"\(k): \(*v.message | "")"}]
				$sorted: [for k, v in $det if (*v.severity | "") == "HEALTH_ERR" {"\(k): \(*v.message | "")"}, for x in $checks {x}]
				$v: *$s.version.version | ""
				$mons: list.Sum([for _, n in $monv {n}])
				$osds: list.Sum([for _, n in $osdv {n}])
				$cap: *$c.capacity | {}
				$gib: 1073741824
				$used: "\(div(*$cap.bytesUsed | 0, $gib)) of \(div(*$cap.bytesTotal | 0, $gib)) GiB used"
				$summary: "Ceph \($v), \($mons) mon\([if $mons != 1 {"s"}, ""][0]), \($osds) OSD\([if $osds != 1 {"s"}, ""][0]), \($used)"
				message: [
					if len($blocked) > 0 {"Deletion blocked: \($blocked[0])"},
					if $deleting {"Deleting: Rook is removing the cluster's daemons"},
					if (*$s.phase | "") == "Failure" {"Failed: \(*$s.message | "see kubectl -n rook-ceph describe cephcluster \(context.name)")"},
					if (*$s.phase | "") != "Ready" {"\(*$s.phase | "Pending"): \(*$s.message | "Rook is bringing the cluster up")"},
					if $health == "HEALTH_ERR" && len($sorted) > 0 {"HEALTH_ERR: \($sorted[0])"},
					if $health == "HEALTH_WARN" && len($sorted) > 0 {"HEALTH_WARN: \($sorted[0])"},
					if $health != "" {"\($health): \($summary)"},
					"Ready: waiting for Ceph to report its health",
				][0]
				"""#
			details: #"""
				import "list"

				$s: *context.output.status | {}
				$c: *$s.ceph | {}
				$monv: *$c.versions.mon | {}
				$osdv: *$c.versions.osd | {}
				$cap: *$c.capacity | {}
				$gib: 1073741824
				health: *$c.health | ""
				cephVersion: *$s.version.version | ""
				mons: list.Sum([for _, n in $monv {n}])
				osds: list.Sum([for _, n in $osdv {n}])
				usedGiB: div(*$cap.bytesUsed | 0, $gib)
				totalGiB: div(*$cap.bytesTotal | 0, $gib)
				"""#
		}
	}
}

template: {
	parameter: {
		// +usage=Ceph image the cluster runs: Squid 19.2 or later, Tentacle 20.2.1 or later (20.2.0 is refused, as Rook warns about its read affinity), or Umbrella 21.2 or later, as a tag such as v20.2.4. Rook upgrades Ceph when it changes, refusing while the cluster is HEALTH_ERR; a downgrade is Ceph's to refuse, not this component's. Default: quay.io/ceph/ceph:v20.2.4
		// +ui:label=Ceph Image
		// +ui:placeholder=quay.io/ceph/ceph:v20.2.4
		cephImage: *"quay.io/ceph/ceph:v20.2.4" | string
		// +usage=Ceph monitors, which keep the cluster map: 3 (the default) or 5, so they keep a quorum when one goes, each on its own node. 1 only with allowSingleMon, for a test cluster
		// +ui:label=Mons
		// +ui:optionLabel=1:1, test clusters only
		mons: *3 | 1 | 5
		// +usage=Allow a single mon, for a test cluster: lose its node and the cluster is gone
		// +ui:advanced
		// +ui:label=Allow a Single Mon
		allowSingleMon: *false | bool
		// +usage=Ceph managers: 2 (the default), one active and one standing by, or 1
		// +ui:label=Managers
		mgrs: *2 | 1
		// +usage=Allow more than one mon or manager on a node, for a cluster with fewer nodes than daemons, such as a test cluster on one node. Losing that node then loses them all
		// +ui:advanced
		// +ui:label=Allow Daemons to Share a Node
		allowMultiplePerNode: *false | bool
		// +usage=The disks Ceph stores data on, an OSD on each: devices named on each node, PVCs from a StorageClass of block volumes, or every empty disk Rook finds
		// +ui:label=Storage
		// +ui:oneOf
		storage: close({
			// +usage=Disks named on each node, such as nvme1n1 or /dev/disk/by-id/..., and nothing else
			// +ui:label=Named Devices
			nodes: [...{
				// +usage=The node's name, as kubectl get nodes shows it (its kubernetes.io/hostname label)
				// +ui:label=Node
				// +ui:placeholder=storage-1
				name: string
				// +usage=The node's disks to make OSDs on, each empty: no partitions and no filesystem
				// +ui:label=Devices
				// +ui:rowKey=name
				devices: [...{
					// +usage=The device, by name under /dev or by a full path, such as nvme1n1 or /dev/disk/by-id/nvme-...
					// +ui:label=Device
					// +ui:placeholder=nvme1n1
					name: string
					// +usage=Ceph's device class for it, which pools can select, such as ssd. Default: what Ceph detects
					// +ui:label=Device Class
					deviceClass?: string
				}]
			}]
		}) | close({
			// +usage=OSDs on PVCs, each a block volume from a StorageClass, such as a cloud's disks
			// +ui:label=Device Sets
			// +ui:rowKey=name
			deviceSets: [...{
				// +usage=The set's name, unique in the cluster
				// +ui:label=Name
				// +ui:placeholder=set1
				name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
				// +usage=How many OSDs, each its own PVC
				// +ui:label=Count
				count: int & >=1
				// +usage=Size of each PVC, such as 100Gi
				// +ui:label=Size
				// +ui:placeholder=100Gi
				// +ui:type=Memory
				size: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
				// +usage=StorageClass of block volumes the PVCs come from, such as gp3: never one of this cluster's own
				// +ui:label=Storage Class
				// +ui:placeholder=gp3
				storageClass: string
				// +usage=Ceph's device class for them, which pools can select, such as ssd
				// +ui:label=Device Class
				deviceClass?: string
			}]
		}) | close({
			// +usage=Every empty disk on every node, as Rook finds it. Rook takes any disk with no partitions and no filesystem, which on k3d, kind or a laptop has wiped the host's own disks: name devices instead unless every node is a storage node
			// +ui:advanced
			// +ui:label=All Empty Disks
			allDevices: close({
				// +usage=Confirm that Rook may take every empty disk it finds on every node. Refused unless true
				// +ui:label=I Understand Rook Takes Every Empty Disk
				confirm: *false | bool
				// +usage=Only disks whose name matches this regular expression, such as ^sd[b-d]
				// +ui:label=Device Filter
				// +ui:placeholder=^sd[b-d]
				deviceFilter?: string
			})
		})
		// +usage=Path on each node where the mons, and OSDs on named devices, keep their configuration and keys. It outlives the cluster: a new cluster on the same nodes can't start until it is emptied (see wipeOnDelete). Default: /var/lib/rook
		// +ui:advanced
		// +ui:label=Data Directory on the Host
		// +ui:placeholder=/var/lib/rook
		dataDirHostPath: *"/var/lib/rook" | =~"^/.+"
		// +usage=Ceph's dashboard, served on a ClusterIP Service in rook-ceph; nothing exposes it outside the cluster
		// +ui:label=Dashboard
		dashboard: {
			// +usage=Run the dashboard
			// +ui:label=Enabled
			enabled: *true | bool
			// +usage=Serve it over HTTPS (port 8443), with a certificate Ceph signs itself
			// +ui:label=HTTPS
			ssl: *true | bool
		}
		// +usage=Encrypt and check every connection to Ceph with msgr2. Kernel clients need Linux 5.11 or later; rbd-nbd and ceph-fuse don't
		// +ui:advanced
		// +ui:label=Require msgr2
		requireMsgr2: *true | bool
		// +usage=Key type of the CSI drivers' Ceph users: aes for nodes on Linux before 7.0, whose kernel clients can't use aes256k
		// +ui:advanced
		// +ui:label=CSI Key Type
		// +ui:optionLabel=aes:AES (kernels before 7.0)
		// +ui:optionLabel=aes256k:AES-256 (kernel 7.0 or later)
		cephxKeyType: *"aes" | "aes256k"
		// +usage=Let Rook make a ServiceMonitor and PrometheusRules for the cluster. Needs the addon's monitoring on, and the Prometheus operator's CRDs
		// +ui:advanced
		// +ui:label=Monitoring
		monitoring: *false | bool
		// +usage=Ceph settings by section and name, such as global: {mon_warn_on_pool_no_redundancy: "false"}, each value a string. Rook applies them once the mons are up
		// +ui:advanced
		// +ui:label=Ceph Config
		// +ui:type=YAML
		cephConfig?: [string]: [string]: string
		// +usage=CPU and memory per daemon. Default: Rook's, none set
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Resources
		resources?: {
			// +usage=CPU and memory for each mon
			// +ui:label=Mon
			mon?: {
				// +usage=What it is guaranteed
				// +ui:label=Requests
				requests?: {
					// +usage=CPU, in cores (0.5) or millicores (500m)
					// +ui:placeholder=500m
					// +ui:label=CPU
					// +ui:type=CPU
					cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
					// +usage=Memory, in bytes or with a suffix such as Mi or Gi
					// +ui:placeholder=1Gi
					// +ui:type=Memory
					memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
				}
				// +usage=The most it may use
				// +ui:label=Limits
				limits?: {
					// +usage=CPU, in cores (0.5) or millicores (500m)
					// +ui:label=CPU
					// +ui:type=CPU
					cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
					// +usage=Memory, in bytes or with a suffix such as Mi or Gi
					// +ui:placeholder=2Gi
					// +ui:type=Memory
					memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
				}
			}
			// +usage=CPU and memory for each manager
			// +ui:label=Manager
			mgr?: {
				// +usage=What it is guaranteed
				// +ui:label=Requests
				requests?: {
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
				// +usage=The most it may use
				// +ui:label=Limits
				limits?: {
					// +usage=CPU, in cores (0.5) or millicores (500m)
					// +ui:label=CPU
					// +ui:type=CPU
					cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
					// +usage=Memory, in bytes or with a suffix such as Mi or Gi
					// +ui:placeholder=1Gi
					// +ui:type=Memory
					memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
				}
			}
			// +usage=CPU and memory for each OSD, which needs 4Gi to run well
			// +ui:label=OSD
			osd?: {
				// +usage=What it is guaranteed
				// +ui:label=Requests
				requests?: {
					// +usage=CPU, in cores (0.5) or millicores (500m)
					// +ui:placeholder=1
					// +ui:label=CPU
					// +ui:type=CPU
					cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
					// +usage=Memory, in bytes or with a suffix such as Mi or Gi
					// +ui:placeholder=4Gi
					// +ui:type=Memory
					memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
				}
				// +usage=The most it may use
				// +ui:label=Limits
				limits?: {
					// +usage=CPU, in cores (0.5) or millicores (500m)
					// +ui:label=CPU
					// +ui:type=CPU
					cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
					// +usage=Memory, in bytes or with a suffix such as Mi or Gi
					// +ui:placeholder=8Gi
					// +ui:type=Memory
					memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
				}
			}
		}
		// +usage=Taints every Ceph daemon tolerates, for dedicated storage nodes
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
		// +usage=Run every Ceph daemon only on nodes with these labels, such as role: storage
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Node Selector
		nodeSelector?: [string]: string
		// +usage=Wipe the cluster's data when this component is deleted: Rook then deletes dataDirHostPath on every node (the mons' data and every key) and wipes the start of each OSD's disk (quick sanitize, zeros, once), so nothing on them can be read back. It also stops Rook changing the cluster from the moment it is set, as Rook takes it to mean the cluster is going: set it only just before removing the component. Refused unless wipeConfirmation is also set. Default: off, and every byte stays on the disks
		// +ui:advanced
		// +ui:label=Wipe Data on Delete
		wipeOnDelete: *false | bool
		// +usage=Confirms wipeOnDelete: yes-really-destroy-data-of- followed by this component's name, such as yes-really-destroy-data-of-ceph. Refused with any other value, or without wipeOnDelete
		// +ui:advanced
		// +ui:label=Wipe Confirmation
		// +ui:showWhen=wipeOnDelete
		wipeConfirmation?: string
	}
	// The Ceph release in the image's tag, as {major, minor, patch}.
	let Tag = [if parameter.cephImage =~ ":v?[0-9]+\\.[0-9]+\\.[0-9]+" {regexp.FindSubmatch(":v?([0-9]+)\\.([0-9]+)\\.([0-9]+)", parameter.cephImage)}, []][0]
	let Ceph = [if len(Tag) == 4 {{major: strconv.Atoi(Tag[1]), minor: strconv.Atoi(Tag[2]), patch: strconv.Atoi(Tag[3])}}, {}][0]
	let Supported = [if Ceph.major != _|_ {
		(Ceph.major == 19 && Ceph.minor >= 2) || (Ceph.major == 20 && (Ceph.minor > 2 || (Ceph.minor == 2 && Ceph.patch >= 1))) || (Ceph.major == 21 && Ceph.minor >= 2)
	}, false][0]
	let Confirm = "yes-really-destroy-data-of-\(context.name)"
	let S = parameter.storage

	_problems: [
		if Ceph.major == _|_ {"cephImage \(parameter.cephImage) has no Ceph version in its tag: name one such as quay.io/ceph/ceph:v20.2.4"},
		if Ceph.major != _|_ if !Supported {"cephImage \(parameter.cephImage) is Ceph \(Ceph.major).\(Ceph.minor).\(Ceph.patch), which Rook 1.21 doesn't run: use Squid 19.2 or later, Tentacle 20.2.1 or later, or Umbrella 21.2 or later"},
		if parameter.mons == 1 if !parameter.allowSingleMon {"mons 1 loses the cluster with its node: set allowSingleMon for a test cluster, or use 3"},
		if S.allDevices != _|_ if !S.allDevices.confirm {"storage.allDevices lets Rook take every empty disk on every node, which has wiped host disks on k3d and kind: set storage.allDevices.confirm to true if every node's empty disks are Ceph's, or name the devices"},
		if parameter.wipeOnDelete if parameter.wipeConfirmation == _|_ {"wipeOnDelete destroys every byte of the cluster's data on every node when this component is deleted: to confirm, set wipeConfirmation to \(Confirm)"},
		if parameter.wipeOnDelete if parameter.wipeConfirmation != _|_ if parameter.wipeConfirmation != Confirm {"wipeConfirmation must be \(Confirm) to wipe this cluster's data on delete"},
		if !parameter.wipeOnDelete if parameter.wipeConfirmation != _|_ {"wipeConfirmation is set but wipeOnDelete is off: remove it, so no wipe is ever one switch away"},
		if S.nodes != _|_ if len(S.nodes) == 0 {"storage.nodes names no node: name each node and its devices"},
		if S.deviceSets != _|_ if len(S.deviceSets) == 0 {"storage.deviceSets lists no set"},
	]

	output: {
		apiVersion: "ceph.rook.io/v1"
		kind:       "CephCluster"
		metadata: {name: context.name, namespace: "rook-ceph"}
		spec: {
			cephVersion: image: parameter.cephImage
			dataDirHostPath: parameter.dataDirHostPath
			mon: {count: parameter.mons, allowMultiplePerNode: parameter.allowMultiplePerNode}
			mgr: {count: parameter.mgrs, allowMultiplePerNode: parameter.allowMultiplePerNode}
			dashboard: {enabled: parameter.dashboard.enabled, ssl: parameter.dashboard.ssl}
			network: connections: requireMsgr2: parameter.requireMsgr2
			security: cephx: csi: keyType: parameter.cephxKeyType
			monitoring: enabled:                    parameter.monitoring
			disruptionManagement: managePodBudgets: true
			priorityClassNames: {all: "system-node-critical", mgr: "system-cluster-critical"}
			storage: {
				if S.nodes != _|_ {
					useAllNodes:   false
					useAllDevices: false
					nodes: [for n in S.nodes {
						name: n.name
						devices: [for d in n.devices {
							name: d.name
							if d.deviceClass != _|_ {config: deviceClass: d.deviceClass}
						}]
					}]
				}
				if S.deviceSets != _|_ {
					useAllNodes:   false
					useAllDevices: false
					storageClassDeviceSets: [for d in S.deviceSets {
						name:     d.name
						count:    d.count
						portable: true
						if d.deviceClass != _|_ {config: deviceClass: d.deviceClass}
						volumeClaimTemplates: [{
							metadata: name: "data"
							spec: {
								resources: requests: storage: d.size
								storageClassName: d.storageClass
								volumeMode:       "Block"
								accessModes: ["ReadWriteOnce"]
							}
						}]
					}]
				}
				if S.allDevices != _|_ {
					useAllNodes: true
					if S.allDevices.deviceFilter == _|_ {useAllDevices: true}
					if S.allDevices.deviceFilter != _|_ {
						useAllDevices: false
						deviceFilter:  S.allDevices.deviceFilter
					}
				}
			}
			if parameter.cephConfig != _|_ {cephConfig: parameter.cephConfig}
			if parameter.resources != _|_ {resources: parameter.resources}
			if parameter.tolerations != _|_ || parameter.nodeSelector != _|_ {
				placement: all: {
					if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
					if parameter.nodeSelector != _|_ {
						nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{
							matchExpressions: [for k, v in parameter.nodeSelector {key: k, operator: "In", values: [v]}]
						}]
					}
				}
			}

			// Rook wipes only with this exact confirmation, and only once the cluster is deleted.
			if parameter.wipeOnDelete if parameter.wipeConfirmation != _|_ if parameter.wipeConfirmation == Confirm {
				cleanupPolicy: {
					confirmation: "yes-really-destroy-data"
					sanitizeDisks: {method: "quick", dataSource: "zero", iteration: 1}
					allowUninstallWithVolumes: false
				}
			}
		}
	}

	errs: _problems
}
