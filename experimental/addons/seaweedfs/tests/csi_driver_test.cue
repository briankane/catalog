import "vela/test"

_csi: {
	definition: "seaweedfs/v1alpha1/csi-driver"
	context: {name: "files-csi", namespace: "storage"}
}

"mounts a store in the Application's namespace, with the driver's defaults and no StorageClass": test.#ComponentRender & _csi & {
	parameter: mount: cluster: name: "files"
	expect: output: {
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "SeaweedCSIDriver"
		metadata: {name: "files-csi", namespace: "storage"}
		spec: {
			seaweedRef: {name: "files", namespace?: _|_} @exact()
			filerAddress?: _|_
			driverName:    "seaweedfs-csi-driver"
			image:         "chrislusf/seaweedfs-csi-driver:v1.4.20"
			mountService: image:  "chrislusf/seaweedfs-mount:v1.4.20"
			controller: replicas: 1
			cacheCapacityMB?: _|_
			node?:            _|_
			storageClass?:    _|_
		}
	}
}

"mounts a store another namespace shares": test.#ComponentRender & _csi & {
	parameter: mount: cluster: {name: "files", namespace: "data"}
	expect: output: spec: {
		seaweedRef: {name: "files", namespace: "data"} @exact()
	}
}

"mounts a filer the operator doesn't run, by address": test.#ComponentRender & _csi & {
	parameter: mount: filerAddress: "legacy-filer.storage:8888"
	expect: output: spec: {filerAddress: "legacy-filer.storage:8888", seaweedRef?: _|_}
}

"refuses a filer address with no port": test.#ComponentRender & _csi & {
	parameter: mount: filerAddress: "legacy-filer.storage"
	expect: error: =~"legacy-filer.storage"
}

"refuses both a store and a filer address": test.#ComponentRender & _csi & {
	parameter: mount: {cluster: name: "files", filerAddress: "legacy-filer.storage:8888"}
	expect: error: =~"mount"
}

"keeps a StorageClass, its replication beside the other parameters": test.#ComponentRender & _csi & {
	parameter: {
		mount: cluster: name: "files"
		driverName:         "files.seaweedfs.com"
		version:            "v1.4.21"
		controllerReplicas: 2
		cacheCapacityMB:    512
		kubeletPath:        "/var/snap/microk8s/common/var/lib/kubelet"
		storageClass: {name: "seaweedfs", default: true, reclaimPolicy: "Retain", bindingMode: "WaitForFirstConsumer", expansion: false, replication: "001", parameters: {collection: "shop", replication: "000"}}
	}
	expect: output: spec: {
		driverName: "files.seaweedfs.com"
		image:      "chrislusf/seaweedfs-csi-driver:v1.4.21"
		mountService: image:  "chrislusf/seaweedfs-mount:v1.4.21"
		controller: replicas: 2
		cacheCapacityMB: 512
		node: kubeletPath: "/var/snap/microk8s/common/var/lib/kubelet"
		storageClass: {
			name:                 "seaweedfs"
			isDefaultClass:       true
			reclaimPolicy:        "Retain"
			volumeBindingMode:    "WaitForFirstConsumer"
			allowVolumeExpansion: false
			parameters: {collection: "shop", replication: "001"} @exact()
		}
	}
}

"a StorageClass left at its defaults takes the driver's name and sets no parameters": test.#ComponentRender & _csi & {
	parameter: {mount: cluster: name: "files", storageClass: {}}
	expect: output: spec: storageClass: {name?: _|_, isDefaultClass: false, reclaimPolicy: "Delete", volumeBindingMode: "Immediate", allowVolumeExpansion: true, parameters?: _|_}
}

"refuses replication that isn't three digits": test.#ComponentRender & _csi & {
	parameter: {mount: cluster: name: "files", storageClass: replication: "2"}
	expect: error: =~"replication"
}

"refuses a driver name the kubelet won't take": test.#ComponentRender & _csi & {
	parameter: {mount: cluster: name: "files", driverName: "Seaweed_CSI"}
	expect: error: =~"Seaweed_CSI"
}

"healthy once Ready, naming the driver, class, filer and readiness": test.#ComponentStatus & _csi & {
	parameter: {mount: cluster: name: "files", storageClass: {}}
	observed: output: status: {
		phase:                "Ready"
		driverName:           "seaweedfs-csi-driver"
		resolvedFilerAddress: "files-filer.storage:8888"
		controller: {desired: 1, ready: 1}
		node: {desired: 3, ready: 3}
		conditions: [{type: "Ready", status: "True", reason: "Ready"}]
	}
	expect: {
		healthy: true
		message: "Ready"
		details: {driverName: "seaweedfs-csi-driver", storageClass: "seaweedfs-csi-driver", filer: "files-filer.storage:8888", controllerReady: "1/1", nodesReady: "3/3"}
	}
}

"says which part isn't ready": test.#ComponentStatus & _csi & {
	parameter: mount: cluster: name: "files"
	observed: output: status: {
		phase: "Degraded"
		controller: {desired: 1, ready: 1}
		node: {desired: 3, ready: 1}
		conditions: [
			{type: "Ready", status: "False", reason: "Degraded", message: "node plugin not ready on every node"},
			{type: "NodeAvailable", status: "False", reason: "Unavailable", message: "1/3 node pods ready"},
		]
	}
	expect: {healthy: false, message: "1/3 node pods ready", details: {controllerReady: "1/1", nodesReady: "1/3", storageClass?: _|_}}
}

"names a driver name another SeaweedCSIDriver already holds": test.#ComponentStatus & _csi & {
	parameter: mount: cluster: name: "files"
	observed: output: status: conditions: [
		{type: "Ready", status: "False", reason: "DriverNameConflict", message: "driver name in use"},
		{type: "DriverNameConflict", status: "True", reason: "Conflict", message: "seaweedfs-csi-driver is managed by data/other-csi"},
	]
	expect: {healthy: false, message: "Driver name taken by another SeaweedCSIDriver: seaweedfs-csi-driver is managed by data/other-csi"}
}

"waits for the operator, which runs CSI drivers only with its switch on": test.#ComponentStatus & _csi & {
	parameter: mount: cluster: name: "files"
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for the SeaweedFS operator, with the addon's csi switch on"}
}
