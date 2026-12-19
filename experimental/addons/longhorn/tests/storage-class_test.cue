import "vela/test"

_sc: {
	definition: "longhorn/v1alpha1/storage-class"
	context: {name: "longhorn", appName: "storage", namespace: *"vela-system" | string, appNamespace: *"vela-system" | string}
}

"renders a three-copy class on Longhorn's driver, not the default, and no snapshot class": test.#ComponentRender & _sc & {
	expect: {
		output: {
			apiVersion: "storage.k8s.io/v1"
			kind:       "StorageClass"
			metadata: {name: "longhorn", annotations?: "storageclass.kubernetes.io/is-default-class"?: _|_}
			provisioner: "driver.longhorn.io"
			parameters: {
				numberOfReplicas:    "3"
				staleReplicaTimeout: "30"
				dataLocality:        "disabled"
				fsType:              "ext4"
				dataEngine:          "v1"
			} @exact()
			allowVolumeExpansion: true
			reclaimPolicy:        "Delete"
			volumeBindingMode:    "Immediate"
		}
		outputs: {} @exact()
	}
}

"names the class, keeps two copies near the pod, and retains on xfs": test.#ComponentRender & _sc & {
	parameter: {name: "longhorn-fast", replicas: 2, dataLocality: "best-effort", reclaimPolicy: "Retain", fsType: "xfs", allowExpansion: false, volumeBindingMode: "WaitForFirstConsumer"}
	expect: output: {
		metadata: name: "longhorn-fast"
		parameters: {numberOfReplicas: "2", dataLocality: "best-effort", fsType: "xfs"}
		allowVolumeExpansion: false
		reclaimPolicy:        "Retain"
		volumeBindingMode:    "WaitForFirstConsumer"
	}
}

"is the default only when asked": test.#ComponentRender & _sc & {
	parameter: default: true
	expect: output: metadata: annotations: {"storageclass.kubernetes.io/is-default-class": "true"} @exact()
}

"selects recurring jobs and groups as Longhorn's JSON": test.#ComponentRender & _sc & {
	parameter: recurringJobs: [{name: "nightly-backup"}, {name: "critical", group: true}]
	expect: output: parameters: recurringJobSelector: #"[{"name":"nightly-backup","isGroup":false},{"name":"critical","isGroup":true}]"#
}

"sends backups to a named target, on tagged disks and nodes, on the V2 engine": test.#ComponentRender & _sc & {
	parameter: {backupTarget: "offsite", diskTags: ["ssd", "fast"], nodeTags: ["storage"], dataEngine: "v2"}
	expect: output: parameters: {backupTargetName: "offsite", diskSelector: "ssd,fast", nodeSelector: "storage", dataEngine: "v2"}
}

"encrypts through node-side Secret references only": test.#ComponentRender & _sc & {
	parameter: encryption: secret: "longhorn-crypto"
	expect: output: parameters: {
		numberOfReplicas:                                   _
		staleReplicaTimeout:                                _
		dataLocality:                                       _
		fsType:                                             _
		dataEngine:                                         _
		encrypted:                                          "true"
		"csi.storage.k8s.io/node-stage-secret-name":        "longhorn-crypto"
		"csi.storage.k8s.io/node-stage-secret-namespace":   "longhorn-system"
		"csi.storage.k8s.io/node-publish-secret-name":      "longhorn-crypto"
		"csi.storage.k8s.io/node-publish-secret-namespace": "longhorn-system"
		"csi.storage.k8s.io/node-expand-secret-name":       "longhorn-crypto"
		"csi.storage.k8s.io/node-expand-secret-namespace":  "longhorn-system"
	} @exact()
}

"makes a VolumeSnapshotClass of backups when asked": test.#ComponentRender & _sc & {
	parameter: snapshotClass: {name: "longhorn-backup", type: "bak", default: true, deletionPolicy: "Retain"}
	expect: outputs: "snapshot-class": {
		apiVersion: "snapshot.storage.k8s.io/v1"
		kind:       "VolumeSnapshotClass"
		metadata: {name: "longhorn-backup", annotations: {"snapshot.storage.kubernetes.io/is-default-class": "true"} @exact()}
		driver: "driver.longhorn.io"
		parameters: {type: "bak"} @exact()
		deletionPolicy: "Retain"
	}
}

"the snapshot class takes the StorageClass's name and makes snapshots by default": test.#ComponentRender & _sc & {
	parameter: snapshotClass: {}
	expect: outputs: "snapshot-class": {metadata: {name: "longhorn", annotations?: "storageclass.kubernetes.io/is-default-class"?: _|_}, parameters: type: "snap", deletionPolicy: "Delete"}
}

"refuses an Application outside vela-system": test.#ComponentRender & _sc & {
	context: {namespace: "shop", appNamespace: "shop"}
	expect: error: =~"only an Application in vela-system makes them"
}

"refuses strict-local with more than one copy": test.#ComponentRender & _sc & {
	parameter: dataLocality: "strict-local"
	expect: error: =~"dataLocality strict-local keeps one copy"
}

"takes strict-local with one copy": test.#ComponentRender & _sc & {
	parameter: {dataLocality: "strict-local", replicas: 1}
	expect: output: parameters: {dataLocality: "strict-local", numberOfReplicas: "1"}
}

"refuses a recurring job listed twice": test.#ComponentRender & _sc & {
	parameter: recurringJobs: [{name: "nightly"}, {name: "nightly"}]
	expect: error: =~"recurringJobs lists nightly twice"
}

"refuses no copies": test.#ComponentRender & _sc & {
	parameter: replicas: 0
	expect: error: _
}

"ready, naming its copies": test.#ComponentStatus & _sc & {
	observed: output: {metadata: name: "longhorn", parameters: numberOfReplicas: "3"}
	expect: {
		healthy: true
		message: "Ready: longhorn keeps 3 copies of each volume"
		details: {storageClass: "longhorn", snapshotClass: "", replicas: "3", dataEngine: "v1"}
	}
}

"ready, naming its snapshot class": test.#ComponentStatus & _sc & {
	parameter: snapshotClass: {}
	observed: {
		output: {metadata: name: "longhorn", parameters: {numberOfReplicas: "2", dataEngine: "v2"}}
		outputs: "snapshot-class": metadata: name: "longhorn"
	}
	expect: {
		healthy: true
		message: "Ready: longhorn keeps 2 copies of each volume; snapshots through longhorn"
		details: {snapshotClass: "longhorn", replicas: "2", dataEngine: "v2"}
	}
}
