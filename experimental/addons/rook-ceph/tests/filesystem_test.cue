import "vela/test"

_f: {
	definition: "rook-ceph/v1alpha1/filesystem"
	context: {name: "shared", appName: "storage", namespace: "vela-system", appNamespace: "vela-system"}
}

_cephfsParameters: {
	clusterID:                                                "rook-ceph"
	fsName:                                                   "shared"
	pool:                                                     "shared-data0"
	"csi.storage.k8s.io/provisioner-secret-name":             "rook-csi-cephfs-provisioner"
	"csi.storage.k8s.io/provisioner-secret-namespace":        "rook-ceph"
	"csi.storage.k8s.io/controller-expand-secret-name":       "rook-csi-cephfs-provisioner"
	"csi.storage.k8s.io/controller-expand-secret-namespace":  "rook-ceph"
	"csi.storage.k8s.io/controller-publish-secret-name":      "rook-csi-cephfs-provisioner"
	"csi.storage.k8s.io/controller-publish-secret-namespace": "rook-ceph"
	"csi.storage.k8s.io/node-stage-secret-name":              "rook-csi-cephfs-node"
	"csi.storage.k8s.io/node-stage-secret-namespace":         "rook-ceph"
}

"renders a filesystem that keeps its pools when deleted, a ReadWriteMany StorageClass and a VolumeSnapshotClass": test.#ComponentRender & _f & {
	expect: {
		output: {
			kind: "CephFilesystem"
			metadata: {name: "shared", namespace: "rook-ceph"}
			spec: {
				metadataPool: {failureDomain: "host", replicated: {size: 3, requireSafeReplicaSize: true}} @exact()
				dataPools: [{name: "data0", failureDomain: "host", replicated: {size: 3, requireSafeReplicaSize: true}}] @exact()
				preserveFilesystemOnDelete: true
				metadataServer: {activeCount: 1, activeStandby: true} @exact()
			} @exact()
		}
		outputs: {
			"storage-class": {
				metadata: {name: "shared", annotations?: "storageclass.kubernetes.io/is-default-class"?: _|_}
				provisioner:          "rook-ceph.cephfs.csi.ceph.com"
				parameters:           _cephfsParameters @exact()
				allowVolumeExpansion: true
				reclaimPolicy:        "Delete"
			}
			"snapshot-class": {
				metadata: {name: "shared", labels: "velero.io/csi-volumesnapshot-class"?: _|_}
				driver: "rook-ceph.cephfs.csi.ceph.com"
				parameters: {
					clusterID:                                         "rook-ceph"
					"csi.storage.k8s.io/snapshotter-secret-name":      "rook-csi-cephfs-provisioner"
					"csi.storage.k8s.io/snapshotter-secret-namespace": "rook-ceph"
				} @exact()
			}
		}
	}
}

"mounts through ceph-fuse when asked": test.#ComponentRender & _f & {
	parameter: storageClass: {name: "ceph-filesystem", mounter: "fuse"}
	expect: outputs: "storage-class": {
		metadata: name: "ceph-filesystem"
		parameters: _cephfsParameters & {mounter: "fuse"} @exact()
	}
}

"maps replicas, metadata servers and the default flag": test.#ComponentRender & _f & {
	parameter: {metadataReplicas: 2, dataReplicas: 2, failureDomain: "zone", activeMDS: 2, standby: false, storageClass: default: true, snapshotClass: velero: true}
	expect: {
		output: spec: {
			metadataPool: {failureDomain: "zone", replicated: size: 2}
			dataPools: [{failureDomain: "zone", replicated: size: 2}]
			metadataServer: {activeCount: 2, activeStandby: false}
		}
		outputs: {
			"storage-class": metadata: annotations: "storageclass.kubernetes.io/is-default-class": "true"
			"snapshot-class": metadata: labels: "velero.io/csi-volumesnapshot-class":              "true"
		}
	}
}

"refuses one replica without allowSingleReplica": test.#ComponentRender & _f & {
	parameter: dataReplicas: 1
	expect: error:           =~"replicas 1 keeps one copy"
}

"takes one replica for a test cluster": test.#ComponentRender & _f & {
	parameter: {metadataReplicas: 1, dataReplicas: 1, allowSingleReplica: true}
	expect: output: spec: dataPools: [{replicated: {size: 1, requireSafeReplicaSize: false}}]
}

"ready, naming its class and mounter": test.#ComponentStatus & _f & {
	parameter: storageClass: mounter: "fuse"
	observed: output: status: phase: "Ready"
	expect: {
		healthy: true
		message: "Ready: claims of StorageClass shared mount through ceph-fuse"
		details: {filesystem: "shared", dataPool: "shared-data0", storageClass: "shared", snapshotClass: "shared"}
	}
}

"waiting for the metadata servers": test.#ComponentStatus & _f & {
	observed: output: status: phase: "Progressing"
	expect: {healthy: false, message: "Progressing: waiting for Rook to start the metadata servers"}
}
