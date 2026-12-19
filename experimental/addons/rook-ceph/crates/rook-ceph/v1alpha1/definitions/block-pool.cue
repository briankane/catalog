"block-pool": {
	type:        "component"
	alias:       "Ceph Block Pool"
	description: "A replicated Ceph pool for block volumes, with a StorageClass for ReadWriteOnce claims through Rook's RBD driver and a VolumeSnapshotClass for their snapshots. Ceph refuses to delete the pool while it holds a volume or a snapshot."
	attributes: {
		workload: {
			definition: {
				apiVersion: "ceph.rook.io/v1"
				kind:       "CephBlockPool"
			}
			type: "cephblockpools.ceph.rook.io"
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
				$blocked: [for c in $conds if (c.type == "DeletionIsBlocked" || c.type == "PoolDeletionIsBlocked") if c.status == "True" if c.message != _|_ {c.message}]
				$deleting: (*$o.metadata.deletionTimestamp | "") != "" || (*$s.phase | "") == "Deleting"
				message: [
					if len($blocked) > 0 {"Deletion blocked: \($blocked[0])"},
					if $deleting {"Deleting"},
					if (*$s.phase | "") == "Failure" {"Failed: \(*$s.message | "see kubectl -n rook-ceph describe cephblockpool \(context.name)")"},
					if (*$s.phase | "") != "Ready" {"\(*$s.phase | "Pending"): waiting for Rook to make the pool"},
					if $on {"Ready: claims of StorageClass \($class) mount through \([if $mounter == "rbd-nbd" {"rbd-nbd"}, "the kernel's rbd module"][0])"},
					"Ready",
				][0]
				"""#
			details: #"""
				$sc: *parameter.storageClass | {}
				$snap: *parameter.snapshotClass | {}
				pool: *parameter.poolName | context.name
				storageClass: [if (*$sc.enabled | true) {*$sc.name | context.name}, ""][0]
				snapshotClass: [if (*$snap.enabled | true) {*$snap.name | context.name}, ""][0]
				"""#
		}
	}
}

template: {
	parameter: {
		// +usage=The pool's name in Ceph. Default: the component's name. .mgr names the pool Ceph's managers keep their data in, for a cluster that must set its replicas, such as a test cluster on one OSD
		// +ui:advanced
		// +ui:label=Pool Name
		poolName?: =~"^[a-z0-9.]([-a-z0-9._]*[a-z0-9])?$"
		// +usage=Copies Ceph keeps of each object, each in its own failure domain. Default: 3. 1 only with allowSingleReplica
		// +ui:label=Replicas
		replicas: *3 | int & >=1 & <=7
		// +usage=Allow one copy of each object, for a test cluster: lose the OSD and its data is gone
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
		// +usage=Ceph device class the pool keeps its data on, such as ssd. Default: any
		// +ui:advanced
		// +ui:label=Device Class
		deviceClass?: string
		// +usage=The StorageClass claims use. Its parameters can't change once made: changing them refuses the update, so pick them up front
		// +ui:label=Storage Class
		storageClass: {
			// +usage=Make the StorageClass
			// +ui:label=Enabled
			enabled: *true | bool
			// +usage=Its name. Default: the component's name
			// +ui:label=Name
			// +ui:placeholder=ceph-block
			name?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			// +usage=Make it the cluster's default StorageClass. Default: off, so it never takes claims meant for another
			// +ui:label=Default
			default: *false | bool
			// +usage=What happens to a volume when its claim goes: Delete removes its data from Ceph, Retain keeps it. Default: Delete
			// +ui:label=Reclaim Policy
			reclaimPolicy: *"Delete" | "Retain"
			// +usage=Let claims grow
			// +ui:label=Allow Expansion
			allowExpansion: *true | bool
			// +usage=Filesystem made on each volume
			// +ui:label=Filesystem
			// +ui:optionLabel=ext4:ext4
			// +ui:optionLabel=xfs:XFS
			fsType: *"ext4" | "xfs"
			// +usage=How nodes map a volume: kernel, the kernel's rbd module, which most nodes have, or rbd-nbd, in user space, for nodes without it. rbd-nbd volumes stop working while the node plugin restarts, an upgrade included
			// +ui:label=Mounter
			// +ui:optionLabel=kernel:Kernel (rbd module)
			// +ui:optionLabel=rbd-nbd:rbd-nbd (user space)
			mounter: *"kernel" | "rbd-nbd"
			// +usage=When a volume is made: Immediate, or WaitForFirstConsumer, once a pod using the claim is scheduled
			// +ui:advanced
			// +ui:label=Volume Binding Mode
			volumeBindingMode: *"Immediate" | "WaitForFirstConsumer"
		}
		// +usage=The VolumeSnapshotClass for the pool's volumes. Needs the VolumeSnapshot CRDs, which the rook-ceph addon brings with its snapshots on
		// +ui:label=Snapshot Class
		snapshotClass: {
			// +usage=Make the VolumeSnapshotClass
			// +ui:label=Enabled
			enabled: *true | bool
			// +usage=Its name. Default: the component's name
			// +ui:label=Name
			// +ui:placeholder=ceph-block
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
	let Driver = "rook-ceph.rbd.csi.ceph.com"
	let Pool = [if parameter.poolName != _|_ {parameter.poolName}, context.name][0]
	let Class = [if parameter.storageClass.name != _|_ {parameter.storageClass.name}, context.name][0]
	let Snap = [if parameter.snapshotClass.name != _|_ {parameter.snapshotClass.name}, context.name][0]

	output: {
		apiVersion: "ceph.rook.io/v1"
		kind:       "CephBlockPool"
		metadata: {name: context.name, namespace: NS}
		spec: {
			if parameter.poolName != _|_ {name: parameter.poolName}
			failureDomain: parameter.failureDomain
			if parameter.deviceClass != _|_ {deviceClass: parameter.deviceClass}
			replicated: {
				size:                   parameter.replicas
				requireSafeReplicaSize: parameter.replicas > 1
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
				// As Rook's example class names them: the CSI users Rook makes for its RBD driver.
				parameters: {
					clusterID:                                                NS
					pool:                                                     Pool
					imageFormat:                                              "2"
					imageFeatures:                                            "layering"
					"csi.storage.k8s.io/provisioner-secret-name":             "rook-csi-rbd-provisioner"
					"csi.storage.k8s.io/provisioner-secret-namespace":        NS
					"csi.storage.k8s.io/controller-expand-secret-name":       "rook-csi-rbd-provisioner"
					"csi.storage.k8s.io/controller-expand-secret-namespace":  NS
					"csi.storage.k8s.io/controller-publish-secret-name":      "rook-csi-rbd-provisioner"
					"csi.storage.k8s.io/controller-publish-secret-namespace": NS
					"csi.storage.k8s.io/node-stage-secret-name":              "rook-csi-rbd-node"
					"csi.storage.k8s.io/node-stage-secret-namespace":         NS
					"csi.storage.k8s.io/controller-modify-secret-name":       "rook-csi-rbd-provisioner"
					"csi.storage.k8s.io/controller-modify-secret-namespace":  NS
					"csi.storage.k8s.io/node-publish-secret-name":            "rook-csi-rbd-node"
					"csi.storage.k8s.io/node-publish-secret-namespace":       NS
					"csi.storage.k8s.io/fstype":                              parameter.storageClass.fsType
					if parameter.storageClass.mounter == "rbd-nbd" {mounter: "rbd-nbd"}
				}
				allowVolumeExpansion: parameter.storageClass.allowExpansion
				reclaimPolicy:        parameter.storageClass.reclaimPolicy
				volumeBindingMode:    parameter.storageClass.volumeBindingMode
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
					"csi.storage.k8s.io/snapshotter-secret-name":      "rook-csi-rbd-provisioner"
					"csi.storage.k8s.io/snapshotter-secret-namespace": NS
				}
				deletionPolicy: parameter.snapshotClass.deletionPolicy
			}
		}
	}

	errs: [
		if parameter.replicas == 1 if !parameter.allowSingleReplica {"replicas 1 keeps one copy of each object, lost with its OSD: set allowSingleReplica for a test cluster, or use 2 or more"},
	]
}
