import "vela/test"

_p: {
	definition: "rook-ceph/v1alpha1/block-pool"
	context: {name: "fast", appName: "storage", namespace: "vela-system", appNamespace: "vela-system"}
}

// Rook's RBD StorageClass parameters as its example class writes them at v1.21.5. A released line never changes
// them: the API server refuses a StorageClass update that does.
_rbdParameters: {
	clusterID:                                                "rook-ceph"
	pool:                                                     "fast"
	imageFormat:                                              "2"
	imageFeatures:                                            "layering"
	"csi.storage.k8s.io/provisioner-secret-name":             "rook-csi-rbd-provisioner"
	"csi.storage.k8s.io/provisioner-secret-namespace":        "rook-ceph"
	"csi.storage.k8s.io/controller-expand-secret-name":       "rook-csi-rbd-provisioner"
	"csi.storage.k8s.io/controller-expand-secret-namespace":  "rook-ceph"
	"csi.storage.k8s.io/controller-publish-secret-name":      "rook-csi-rbd-provisioner"
	"csi.storage.k8s.io/controller-publish-secret-namespace": "rook-ceph"
	"csi.storage.k8s.io/node-stage-secret-name":              "rook-csi-rbd-node"
	"csi.storage.k8s.io/node-stage-secret-namespace":         "rook-ceph"
	"csi.storage.k8s.io/controller-modify-secret-name":       "rook-csi-rbd-provisioner"
	"csi.storage.k8s.io/controller-modify-secret-namespace":  "rook-ceph"
	"csi.storage.k8s.io/node-publish-secret-name":            "rook-csi-rbd-node"
	"csi.storage.k8s.io/node-publish-secret-namespace":       "rook-ceph"
	"csi.storage.k8s.io/fstype":                              "ext4"
}

"renders a three-replica pool, its StorageClass and its VolumeSnapshotClass, neither the default": test.#ComponentRender & _p & {
	expect: {
		output: {
			apiVersion: "ceph.rook.io/v1"
			kind:       "CephBlockPool"
			metadata: {name: "fast", namespace: "rook-ceph"}
			spec: {
				failureDomain: "host"
				replicated: {size: 3, requireSafeReplicaSize: true} @exact()
				name?:        _|_
				deviceClass?: _|_
			} @exact()
		}
		outputs: {
			"storage-class": {
				apiVersion: "storage.k8s.io/v1"
				kind:       "StorageClass"
				metadata: {name: "fast", annotations?: "storageclass.kubernetes.io/is-default-class"?: _|_}
				provisioner:          "rook-ceph.rbd.csi.ceph.com"
				parameters:           _rbdParameters @exact()
				allowVolumeExpansion: true
				reclaimPolicy:        "Delete"
				volumeBindingMode:    "Immediate"
			}
			"snapshot-class": {
				apiVersion: "snapshot.storage.k8s.io/v1"
				kind:       "VolumeSnapshotClass"
				metadata: {name: "fast", labels: "velero.io/csi-volumesnapshot-class"?: _|_}
				driver: "rook-ceph.rbd.csi.ceph.com"
				parameters: {
					clusterID:                                         "rook-ceph"
					"csi.storage.k8s.io/snapshotter-secret-name":      "rook-csi-rbd-provisioner"
					"csi.storage.k8s.io/snapshotter-secret-namespace": "rook-ceph"
				} @exact()
				deletionPolicy: "Delete"
			}
		}
	}
}

"names its classes, makes the StorageClass the default only when asked, and labels the snapshot class for velero": test.#ComponentRender & _p & {
	parameter: {
		storageClass: {name: "ceph-block", default: true, reclaimPolicy: "Retain", fsType: "xfs", allowExpansion: false, volumeBindingMode: "WaitForFirstConsumer"}
		snapshotClass: {name: "ceph-block-snap", velero: true, deletionPolicy: "Retain"}
	}
	expect: outputs: {
		"storage-class": {
			metadata: {name: "ceph-block", annotations: {"storageclass.kubernetes.io/is-default-class": "true"} @exact()}
			parameters: "csi.storage.k8s.io/fstype": "xfs"
			allowVolumeExpansion: false
			reclaimPolicy:        "Retain"
			volumeBindingMode:    "WaitForFirstConsumer"
		}
		"snapshot-class": {
			metadata: {name: "ceph-block-snap", labels: "velero.io/csi-volumesnapshot-class": "true"}
			deletionPolicy: "Retain"
		}
	}
}

"maps volumes through rbd-nbd when asked": test.#ComponentRender & _p & {
	parameter: storageClass: mounter: "rbd-nbd"
	expect: outputs: "storage-class": {
		parameters: _rbdParameters & {mounter: "rbd-nbd"} @exact()
	}
}

"makes neither class when switched off": test.#ComponentRender & _p & {
	parameter: {storageClass: enabled: false, snapshotClass: enabled: false}
	expect: outputs: {"storage-class"?: _|_, "snapshot-class"?: _|_}
}

"names Ceph's pool, such as .mgr, keeping the component's name for the CR": test.#ComponentRender & _p & {
	parameter: {poolName: ".mgr", replicas: 1, allowSingleReplica: true, failureDomain: "osd", deviceClass: "ssd", storageClass: enabled: false}
	expect: output: {
		metadata: name: "fast"
		spec: {name: ".mgr", failureDomain: "osd", deviceClass: "ssd", replicated: {size: 1, requireSafeReplicaSize: false}}
	}
}

"refuses one replica without allowSingleReplica": test.#ComponentRender & _p & {
	parameter: replicas: 1
	expect: error:       =~"replicas 1 keeps one copy of each object"
}

"ready, naming its class and mounter": test.#ComponentStatus & _p & {
	parameter: storageClass: {name: "ceph-block", mounter: "rbd-nbd"}
	observed: output: status: phase: "Ready"
	expect: {
		healthy: true
		message: "Ready: claims of StorageClass ceph-block mount through rbd-nbd"
		details: {pool: "fast", storageClass: "ceph-block", snapshotClass: "fast"}
	}
}

"ready on the kernel mounter by default": test.#ComponentStatus & _p & {
	observed: output: status: phase: "Ready"
	expect: {healthy: true, message: "Ready: claims of StorageClass fast mount through the kernel's rbd module"}
}

"waiting for Rook": test.#ComponentStatus & _p & {
	observed: output: {}
	expect: {healthy: false, message: "Pending: waiting for Rook to make the pool"}
}

"says what blocks its deletion": test.#ComponentStatus & _p & {
	observed: output: {
		metadata: deletionTimestamp: "2026-12-19T10:00:00Z"
		status: {phase: "Ready", conditions: [{type: "PoolDeletionIsBlocked", status: "True", reason: "PoolNotEmpty", message: "pool fast has 2 images and 1 snapshots"}]}
	}
	expect: {healthy: true, message: "Deletion blocked: pool fast has 2 images and 1 snapshots"}
}
