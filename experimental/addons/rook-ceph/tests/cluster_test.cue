import "vela/test"

// _s is the component with no storage, for cases that set their own; _c names one device.
_s: {
	definition: "rook-ceph/v1alpha1/cluster"
	context: {name: "ceph", appName: "storage", namespace: "vela-system", appNamespace: "vela-system"}
}
_c: _s & {parameter: storage: nodes: [{name: "storage-1", devices: [{name: "nvme1n1"}]}]}

// --- the CephCluster ---

"renders a three-mon cluster on the devices named, and nothing else": test.#ComponentRender & _c & {
	expect: output: {
		apiVersion: "ceph.rook.io/v1"
		kind:       "CephCluster"
		metadata: {name: "ceph", namespace: "rook-ceph"}
		spec: {
			cephVersion: {image: "quay.io/ceph/ceph:v20.2.4"} @exact()
			dataDirHostPath: "/var/lib/rook"
			mon: {count: 3, allowMultiplePerNode: false} @exact()
			mgr: {count: 2, allowMultiplePerNode: false} @exact()
			dashboard: {enabled: true, ssl: true} @exact()
			network: connections: requireMsgr2: true
			security: cephx: csi: keyType: "aes"
			monitoring: enabled:                    false
			disruptionManagement: managePodBudgets: true
			priorityClassNames: {all: "system-node-critical", mgr: "system-cluster-critical"}
			storage: {
				useAllNodes:   false
				useAllDevices: false
				nodes: [{name: "storage-1", devices: [{name: "nvme1n1"}] @exact()}] @exact()
			} @exact()
			cleanupPolicy?: _|_
			cephConfig?:    _|_
			resources?:     _|_
			placement?:     _|_
		} @exact()
	}
}

"never sets a cleanup policy by default, so Rook keeps every byte when the cluster goes": test.#ComponentRender & _c & {
	parameter: {mons: 5, mgrs: 1, dashboard: enabled: false}
	expect: output: spec: cleanupPolicy?: _|_
}

"names a device class": test.#ComponentRender & _s & {
	parameter: storage: nodes: [{name: "storage-1", devices: [{name: "/dev/disk/by-id/nvme-a", deviceClass: "ssd"}]}]
	expect: output: spec: storage: nodes: [{devices: [{name: "/dev/disk/by-id/nvme-a", config: {deviceClass: "ssd"} @exact()}]}]
}

"puts OSDs on block PVCs from a StorageClass": test.#ComponentRender & _s & {
	parameter: storage: deviceSets: [{name: "set1", count: 3, size: "100Gi", storageClass: "gp3"}]
	expect: output: spec: {
		storage: {
			useAllNodes:   false
			useAllDevices: false
			storageClassDeviceSets: [{
				name:     "set1"
				count:    3
				portable: true
				volumeClaimTemplates: [{
					metadata: name: "data"
					spec: {
						resources: requests: storage: "100Gi"
						storageClassName: "gp3"
						volumeMode:       "Block"
						accessModes: ["ReadWriteOnce"]
					}
				}]
			}] @exact()
			nodes?: _|_
		} @exact()
	}
}

"refuses every empty disk without the confirmation": test.#ComponentRender & _s & {
	parameter: storage: allDevices: {}
	expect: error: =~"storage.allDevices lets Rook take every empty disk on every node"
}

"takes every empty disk once confirmed": test.#ComponentRender & _s & {
	parameter: storage: allDevices: confirm: true
	expect: output: spec: {
		storage: {useAllNodes: true, useAllDevices: true} @exact()
	}
}

"takes every empty disk matching a filter": test.#ComponentRender & _s & {
	parameter: storage: allDevices: {confirm: true, deviceFilter: "^sd[b-d]"}
	expect: output: spec: {
		storage: {useAllNodes: true, useAllDevices: false, deviceFilter: "^sd[b-d]"} @exact()
	}
}

"refuses storage that names no node": test.#ComponentRender & _s & {
	parameter: storage: nodes: []
	expect: error: =~"storage.nodes names no node"
}

"refuses storage with two kinds at once": test.#ComponentRender & _s & {
	parameter: storage: {nodes: [{name: "a", devices: [{name: "sdb"}]}], deviceSets: [{name: "s", count: 1, size: "1Gi", storageClass: "x"}]}
	expect: error: _
}

// --- mons, managers and Ceph versions ---

"refuses a single mon without allowSingleMon": test.#ComponentRender & _c & {
	parameter: mons: 1
	expect: error:   =~"mons 1 loses the cluster with its node"
}

"takes a single mon and a single manager for a test cluster on one node": test.#ComponentRender & _c & {
	parameter: {mons: 1, allowSingleMon: true, mgrs: 1, allowMultiplePerNode: true}
	expect: output: spec: {
		mon: {count: 1, allowMultiplePerNode: true}
		mgr: {count: 1, allowMultiplePerNode: true}
	}
}

"refuses two mons, which lose their quorum with one": test.#ComponentRender & _c & {
	parameter: mons: 2
	expect: error:   _
}

"runs each supported Ceph line": test.#ComponentRender & _c & {
	parameter: cephImage: "quay.io/ceph/ceph:v19.2.3"
	expect: output: spec: cephVersion: image: "quay.io/ceph/ceph:v19.2.3"
}

"runs Tentacle from 20.2.1": test.#ComponentRender & _c & {
	parameter: cephImage: "registry.example.com/ceph/ceph:v20.2.1"
	expect: output: spec: cephVersion: image: "registry.example.com/ceph/ceph:v20.2.1"
}

"runs Umbrella from 21.2": test.#ComponentRender & _c & {
	parameter: cephImage: "quay.io/ceph/ceph:v21.2.0"
	expect: output: spec: cephVersion: image: "quay.io/ceph/ceph:v21.2.0"
}

"refuses Tentacle 20.2.0": test.#ComponentRender & _c & {
	parameter: cephImage: "quay.io/ceph/ceph:v20.2.0"
	expect: error:        =~"is Ceph 20.2.0, which Rook 1.21 doesn't run"
}

"refuses Reef": test.#ComponentRender & _c & {
	parameter: cephImage: "quay.io/ceph/ceph:v18.2.7"
	expect: error:        =~"is Ceph 18.2.7, which Rook 1.21 doesn't run"
}

"refuses Squid before 19.2": test.#ComponentRender & _c & {
	parameter: cephImage: "quay.io/ceph/ceph:v19.1.0"
	expect: error:        =~"is Ceph 19.1.0"
}

"refuses an image with no version in its tag": test.#ComponentRender & _c & {
	parameter: cephImage: "quay.io/ceph/ceph:latest"
	expect: error:        =~"has no Ceph version in its tag"
}

// --- settings ---

"maps the settings onto the cluster": test.#ComponentRender & _c & {
	parameter: {
		dataDirHostPath: "/data/rook"
		dashboard: ssl: false
		requireMsgr2: false
		cephxKeyType: "aes256k"
		monitoring:   true
		cephConfig: global: mon_warn_on_pool_no_redundancy: "false"
		resources: osd: {requests: {cpu: "1", memory: "4Gi"}, limits: memory: "8Gi"}
		tolerations: [{key: "storage", operator: "Exists", effect: "NoSchedule"}]
		nodeSelector: role: "storage"
	}
	expect: output: spec: {
		dataDirHostPath: "/data/rook"
		dashboard: ssl: false
		network: connections: requireMsgr2: false
		security: cephx: csi: keyType: "aes256k"
		monitoring: enabled: true
		cephConfig: {global: {mon_warn_on_pool_no_redundancy: "false"} @exact()} @exact()
		resources: {osd: {requests: {cpu: "1", memory: "4Gi"}, limits: memory: "8Gi"}} @exact()
		placement: {all: {
			tolerations: [{key: "storage", operator: "Exists", effect: "NoSchedule"}] @exact()
			nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: {
				nodeSelectorTerms: [{matchExpressions: [{key: "role", operator: "In", values: ["storage"]}] @exact()}] @exact()
			}
		} @exact()
		} @exact()
	}
}

// --- wiping on delete ---

"refuses wipeOnDelete without its confirmation, saying what to type": test.#ComponentRender & _c & {
	parameter: wipeOnDelete: true
	expect: error:           =~"wipeOnDelete destroys every byte of the cluster's data on every node when this component is deleted: to confirm, set wipeConfirmation to yes-really-destroy-data-of-ceph"
}

"refuses a confirmation that doesn't name this cluster": test.#ComponentRender & _c & {
	parameter: {wipeOnDelete: true, wipeConfirmation: "yes-really-destroy-data"}
	expect: error: =~"wipeConfirmation must be yes-really-destroy-data-of-ceph"
}

"refuses a confirmation left behind with wipeOnDelete off": test.#ComponentRender & _c & {
	parameter: wipeConfirmation: "yes-really-destroy-data-of-ceph"
	expect: error:               =~"wipeConfirmation is set but wipeOnDelete is off"
}

"sets Rook's cleanup policy once confirmed, and still waits for every volume": test.#ComponentRender & _c & {
	parameter: {wipeOnDelete: true, wipeConfirmation: "yes-really-destroy-data-of-ceph"}
	expect: output: spec: {
		cleanupPolicy: {
			confirmation: "yes-really-destroy-data"
			sanitizeDisks: {method: "quick", dataSource: "zero", iteration: 1} @exact()
			allowUninstallWithVolumes: false
		} @exact()
	}
}

// --- status ---

_ready: {
	status: {
		phase: *"Ready" | string
		state: "Created"
		version: {image: "quay.io/ceph/ceph:v20.2.4", version: "20.2.4-0"}
		ceph: {
			health: *"HEALTH_OK" | string
			capacity: {bytesTotal: 21474836480, bytesUsed: 1073741824, bytesAvailable: 20401094656}
			versions: {
				mon: {"ceph version 20.2.4 tentacle (stable)": 3}
				osd: {"ceph version 20.2.4 tentacle (stable)": 4}
			}
		}
	}
}

"healthy on HEALTH_OK, with what it runs and holds": test.#ComponentStatus & _c & {
	observed: output: _ready
	expect: {
		healthy: true
		message: "HEALTH_OK: Ceph 20.2.4-0, 3 mons, 4 OSDs, 1 of 20 GiB used"
		details: {health: "HEALTH_OK", cephVersion: "20.2.4-0", mons: "3", osds: "4", usedGiB: "1", totalGiB: "20"}
	}
}

"healthy on HEALTH_WARN, saying why": test.#ComponentStatus & _c & {
	observed: output: _ready & {status: ceph: {
		health: "HEALTH_WARN"
		details: POOL_NO_REDUNDANCY: {severity: "HEALTH_WARN", message: "1 pool(s) have no replicas configured"}
	}}
	expect: {healthy: true, message: "HEALTH_WARN: POOL_NO_REDUNDANCY: 1 pool(s) have no replicas configured"}
}

"unhealthy on HEALTH_ERR, the error first": test.#ComponentStatus & _c & {
	observed: output: _ready & {status: ceph: {
		health: "HEALTH_ERR"
		details: {
			AAA_WARN: {severity: "HEALTH_WARN", message: "a warning"}
			MON_DOWN: {severity: "HEALTH_ERR", message: "1/3 mons down"}
		}
	}}
	expect: {healthy: false, message: "HEALTH_ERR: MON_DOWN: 1/3 mons down"}
}

"unhealthy while Rook brings it up": test.#ComponentStatus & _c & {
	observed: output: status: {phase: "Progressing", message: "Configuring Ceph Mons"}
	expect: {healthy: false, message: "Progressing: Configuring Ceph Mons"}
}

"unhealthy before any status": test.#ComponentStatus & _c & {
	observed: output: {}
	expect: {healthy: false, message: "Pending: Rook is bringing the cluster up"}
}

"says what blocks its deletion": test.#ComponentStatus & _c & {
	observed: output: _ready & {
		metadata: deletionTimestamp: "2026-12-19T10:00:00Z"
		status: {
			phase: "Deleting"
			conditions: [{type: "DeletionIsBlocked", status: "True", reason: "ObjectHasDependents", message: "CephCluster \"rook-ceph/ceph\" will not be deleted until all dependents are removed: CephBlockPool: [fast]"}]
		}
	}
	expect: {healthy: false, message: "Deletion blocked: CephCluster \"rook-ceph/ceph\" will not be deleted until all dependents are removed: CephBlockPool: [fast]"}
}
