filesystem: {
	type:        "component"
	alias:       "Ceph Filesystem"
	description: "A shared CephFS filesystem, with its metadata servers, a StorageClass for ReadWriteMany claims through Rook's CephFS driver and a VolumeSnapshotClass. Rook keeps the filesystem's pools when the component goes, and refuses to delete it while it holds a volume."
	attributes: {
		workload: {
			definition: {
				apiVersion: "ceph.rook.io/v1"
				kind:       "CephFilesystem"
			}
			type: "cephfilesystems.ceph.rook.io"
		}
		status: {
			healthPolicy: #"""
				isHealth: (*context.output.status.phase | "") == "Ready"
				"""#
			customStatus: #"""
				$o: *context.output | {}
				$s: *$o.status | {}
				$sc: *parameter.storageClass | {}
				$class: *$sc.name | context.name
				$on: *$sc.enabled | true
				$mounter: *$sc.mounter | "kernel"
				$conds: *$s.conditions | []
				$blocked: [for c in $conds if c.type == "DeletionIsBlocked" if c.status == "True" if c.message != _|_ {c.message}]
				$deleting: (*$o.metadata.deletionTimestamp | "") != "" || (*$s.phase | "") == "Deleting"
				message: [
					if len($blocked) > 0 {"Deletion blocked: \($blocked[0])"},
					if $deleting {"Deleting"},
					if (*$s.phase | "") == "Failure" {"Failed: \(*$s.message | "see kubectl -n rook-ceph describe cephfilesystem \(context.name)")"},
					if (*$s.phase | "") != "Ready" {"\(*$s.phase | "Pending"): waiting for Rook to start the metadata servers"},
					if $on {"Ready: claims of StorageClass \($class) mount through \([if $mounter == "fuse" {"ceph-fuse"}, "the kernel's ceph module"][0])"},
					"Ready",
				][0]
				"""#
			details: #"""
				$sc: *parameter.storageClass | {}
				$snap: *parameter.snapshotClass | {}
				filesystem: context.name
				dataPool: "\(context.name)-data0"
				storageClass: [if (*$sc.enabled | true) {*$sc.name | context.name}, ""][0]
				snapshotClass: [if (*$snap.enabled | true) {*$snap.name | context.name}, ""][0]
				"""#
		}
	}
}

template: {
	parameter: {
		// +usage=Copies Ceph keeps of the filesystem's metadata. Default: 3. 1 only with allowSingleReplica
		// +ui:label=Metadata Replicas
		metadataReplicas: *3 | int & >=1 & <=7
		// +usage=Copies Ceph keeps of each file's data. Default: 3. 1 only with allowSingleReplica
		// +ui:label=Data Replicas
		dataReplicas: *3 | int & >=1 & <=7
		// +usage=Allow one copy, for a test cluster: lose the OSD and the filesystem is gone
		// +ui:advanced
		// +ui:label=Allow a Single Replica
		allowSingleReplica: *false | bool
		// +usage=What each copy must be apart from the others: host, osd (for a cluster on one node), zone or rack. Default: host
		// +ui:label=Failure Domain
		// +ui:optionLabel=host:Host
		// +ui:optionLabel=osd:OSD
		// +ui:optionLabel=zone:Zone
		// +ui:optionLabel=rack:Rack
		failureDomain: *"host" | "osd" | "zone" | "rack"
		// +usage=Active metadata servers. More serve more clients at once; 1 suits most filesystems. Default: 1
		// +ui:label=Active Metadata Servers
		activeMDS: *1 | int & >=1 & <=16
		// +usage=Keep a standby metadata server replaying each active one's journal, so it takes over in seconds
		// +ui:label=Hot Standby
		standby: *true | bool
		// +usage=The StorageClass claims use. Its parameters can't change once made: changing them refuses the update, so pick them up front
		// +ui:label=Storage Class
		storageClass: {
			// +usage=Make the StorageClass
			// +ui:label=Enabled
			enabled: *true | bool
			// +usage=Its name. Default: the component's name
			// +ui:label=Name
			// +ui:placeholder=ceph-filesystem
			name?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			// +usage=Make it the cluster's default StorageClass. Default: off, so it never takes claims meant for another
			// +ui:label=Default
			default: *false | bool
			// +usage=What happens to a volume when its claim goes: Delete removes its subvolume from the filesystem, Retain keeps it. Default: Delete
			// +ui:label=Reclaim Policy
			reclaimPolicy: *"Delete" | "Retain"
			// +usage=Let claims grow
			// +ui:label=Allow Expansion
			allowExpansion: *true | bool
			// +usage=How nodes mount a volume: kernel, the kernel's ceph module, which most nodes have, or fuse, ceph-fuse in user space, for nodes without it. ceph-fuse mounts stop working while the node plugin restarts, an upgrade included
			// +ui:label=Mounter
			// +ui:optionLabel=kernel:Kernel (ceph module)
			// +ui:optionLabel=fuse:ceph-fuse (user space)
			mounter: *"kernel" | "fuse"
		}
		// +usage=The VolumeSnapshotClass for the filesystem's volumes. Needs the VolumeSnapshot CRDs, which the rook-ceph addon brings with its snapshots on
		// +ui:label=Snapshot Class
		snapshotClass: {
			// +usage=Make the VolumeSnapshotClass
			// +ui:label=Enabled
			enabled: *true | bool
			// +usage=Its name. Default: the component's name
			// +ui:label=Name
			// +ui:placeholder=ceph-filesystem
			name?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			// +usage=Label it for velero, whose CSI snapshots take the class of the driver labelled velero.io/csi-volumesnapshot-class
			// +ui:label=Velero
			velero: *false | bool
			// +usage=What happens to a snapshot's data when the VolumeSnapshot goes. Default: Delete
			// +ui:label=Deletion Policy
			deletionPolicy: *"Delete" | "Retain"
		}
	}

	let NS = "rook-ceph"
	let Driver = "rook-ceph.cephfs.csi.ceph.com"
	let Class = [if parameter.storageClass.name != _|_ {parameter.storageClass.name}, context.name][0]
	let Snap = [if parameter.snapshotClass.name != _|_ {parameter.snapshotClass.name}, context.name][0]

	output: {
		apiVersion: "ceph.rook.io/v1"
		kind:       "CephFilesystem"
		metadata: {name: context.name, namespace: NS}
		spec: {
			metadataPool: {
				failureDomain: parameter.failureDomain
				replicated: {size: parameter.metadataReplicas, requireSafeReplicaSize: parameter.metadataReplicas > 1}
			}
			dataPools: [{
				name:          "data0"
				failureDomain: parameter.failureDomain
				replicated: {size: parameter.dataReplicas, requireSafeReplicaSize: parameter.dataReplicas > 1}
			}]
			// Deleting the component leaves the filesystem's pools and their data in Ceph.
			preserveFilesystemOnDelete: true
			metadataServer: {
				activeCount:   parameter.activeMDS
				activeStandby: parameter.standby
			}
		}
	}
	outputs: {
		if parameter.storageClass.enabled {
			"storage-class": {
				apiVersion: "storage.k8s.io/v1"
				kind:       "StorageClass"
				metadata: {
					name: Class
					if parameter.storageClass.default {annotations: "storageclass.kubernetes.io/is-default-class": "true"}
				}
				provisioner: Driver
				// As Rook's example class names them: the CSI users Rook makes for its CephFS driver.
				parameters: {
					clusterID:                                                NS
					fsName:                                                   context.name
					pool:                                                     "\(context.name)-data0"
					"csi.storage.k8s.io/provisioner-secret-name":             "rook-csi-cephfs-provisioner"
					"csi.storage.k8s.io/provisioner-secret-namespace":        NS
					"csi.storage.k8s.io/controller-expand-secret-name":       "rook-csi-cephfs-provisioner"
					"csi.storage.k8s.io/controller-expand-secret-namespace":  NS
					"csi.storage.k8s.io/controller-publish-secret-name":      "rook-csi-cephfs-provisioner"
					"csi.storage.k8s.io/controller-publish-secret-namespace": NS
					"csi.storage.k8s.io/node-stage-secret-name":              "rook-csi-cephfs-node"
					"csi.storage.k8s.io/node-stage-secret-namespace":         NS
					if parameter.storageClass.mounter == "fuse" {mounter: "fuse"}
				}
				allowVolumeExpansion: parameter.storageClass.allowExpansion
				reclaimPolicy:        parameter.storageClass.reclaimPolicy
			}
		}
		if parameter.snapshotClass.enabled {
			"snapshot-class": {
				apiVersion: "snapshot.storage.k8s.io/v1"
				kind:       "VolumeSnapshotClass"
				metadata: {
					name: Snap
					if parameter.snapshotClass.velero {labels: "velero.io/csi-volumesnapshot-class": "true"}
				}
				driver: Driver
				parameters: {
					clusterID:                                         NS
					"csi.storage.k8s.io/snapshotter-secret-name":      "rook-csi-cephfs-provisioner"
					"csi.storage.k8s.io/snapshotter-secret-namespace": NS
				}
				deletionPolicy: parameter.snapshotClass.deletionPolicy
			}
		}
	}

	errs: [
		if parameter.metadataReplicas == 1 || parameter.dataReplicas == 1 if !parameter.allowSingleReplica {"replicas 1 keeps one copy, lost with its OSD: set allowSingleReplica for a test cluster, or use 2 or more"},
	]
}
