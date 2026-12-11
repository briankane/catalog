import "vela/test"

_cluster: {
	definition: "cloudnative-pg/v1alpha1/cluster"
	context: {name: "orders-db", namespace: "shop", appName: "shop"}
}

_plugin: "barman-cloud.cloudnative-pg.io"

"one instance of Postgres 18 from the addon's catalog, with an app database and no superuser": test.#ComponentRender & _cluster & {
	parameter: {}
	expect: {
		output: {
			apiVersion: "postgresql.cnpg.io/v1"
			kind:       "Cluster"
			metadata: {name: "orders-db", namespace: "shop"}
			spec: {
				instances: 1
				imageCatalogRef: {apiGroup: "postgresql.cnpg.io", kind: "ClusterImageCatalog", name: "cloudnative-pg", major: 18} @exact()
				storage: {size: "10Gi"} @exact()
				bootstrap: {initdb: {database: "app", owner: "app"} @exact()} @exact()
				enableSuperuserAccess: false
				enablePDB:             false
				imageName?:            _|_
				walStorage?:           _|_
				resources?:            _|_
				postgresql?:           _|_
				plugins?:              _|_
				externalClusters?:     _|_
				backup?:               _|_
				monitoring?:           _|_
				affinity?:             _|_
			} @exact()
		}
		outputs: "pod-monitor"?: _|_
	}
}

"instances, version, storage and resources": test.#ComponentRender & _cluster & {
	parameter: {
		instances:       3
		postgresVersion: 17
		storage: {size: "50Gi", class: "fast"}
		walStorage: size: "10Gi"
		resources: {requests: {cpu: "500m", memory: "1Gi"}, limits: memory: "1Gi"}
		parameters: {max_connections: "200", shared_buffers: "256MB"}
	}
	expect: output: spec: {
		instances: 3
		imageCatalogRef: major: 17
		storage: {size: "50Gi", storageClass: "fast"} @exact()
		walStorage: {size: "10Gi"} @exact()
		resources: {requests: {cpu: "500m", memory: "1Gi"}, limits: memory: "1Gi"}
		postgresql: {
			parameters: {max_connections: "200", shared_buffers: "256MB"} @exact()
		}
		enablePDB: true
	}
}

"refuses a Postgres major the operator doesn't run": test.#ComponentRender & _cluster & {
	parameter: postgresVersion: 14
	expect: error:              =~"postgresVersion"
}

"image replaces the catalog": test.#ComponentRender & _cluster & {
	parameter: image: "registry.example.com/postgres:18.7-postgis"
	expect: output: spec: {
		imageName:        "registry.example.com/postgres:18.7-postgis"
		imageCatalogRef?: _|_
	}
}

"podDisruptionBudget overrides the instance count's choice": test.#ComponentRender & _cluster & {
	parameter: {instances: 3, podDisruptionBudget: false}
	expect: output: spec: enablePDB: false
}

"initdb names the database, its owner, and an existing Secret for the owner's password": test.#ComponentRender & _cluster & {
	parameter: bootstrap: initdb: {database: "orders", owner: "orders", secret: "orders-db-owner"}
	expect: output: spec: {
		bootstrap: {initdb: {database: "orders", owner: "orders", secret: {name: "orders-db-owner"} @exact()} @exact()} @exact()
	}
}

"superuserAccess has the operator make the superuser's Secret": test.#ComponentRender & _cluster & {
	parameter: superuserAccess: true
	expect: output: spec: enableSuperuserAccess: true
}

"backup archives WAL to an object store through the Barman Cloud Plugin": test.#ComponentRender & _cluster & {
	parameter: backup: objectStore: "s3-store"
	expect: output: spec: {
		plugins: [{name: _plugin, isWALArchiver: true, parameters: {barmanObjectName: "s3-store"} @exact()}] @exact()
		backup?: _|_
	}
}

"backup's serverName sets the folder the cluster archives into": test.#ComponentRender & _cluster & {
	parameter: backup: {objectStore: "s3-store", serverName: "orders-db-2"}
	expect: output: spec: plugins: [{parameters: {barmanObjectName: "s3-store", serverName: "orders-db-2"} @exact()}]
}

"recovery restores another cluster's backups, up to a point in time": test.#ComponentRender & _cluster & {
	parameter: bootstrap: recovery: {objectStore: "s3-store", cluster: "orders-db-old", targetTime: "2026-12-11T10:00:00Z"}
	expect: output: spec: {
		bootstrap: {recovery: {source: "origin", recoveryTarget: {targetTime: "2026-12-11T10:00:00Z"} @exact()} @exact()} @exact()
		externalClusters: [{name: "origin", plugin: {name: _plugin, parameters: {barmanObjectName: "s3-store", serverName: "orders-db-old"} @exact()} @exact()}] @exact()
		plugins?: _|_
	}
}

"recovery and backup to the same store under another name": test.#ComponentRender & _cluster & {
	parameter: {
		bootstrap: recovery: {objectStore: "s3-store", cluster: "orders-db-old"}
		backup: objectStore: "s3-store"
	}
	expect: output: spec: {
		bootstrap: recovery: {source: "origin", recoveryTarget?: _|_}
		plugins: [{parameters: barmanObjectName: "s3-store"}]
	}
}

"refuses archiving over the backups it restores from": test.#ComponentRender & _cluster & {
	parameter: {
		bootstrap: recovery: {objectStore: "s3-store", cluster: "orders-db"}
		backup: objectStore: "s3-store"
	}
	expect: error: =~"would archive into s3-store/orders-db, the backups it restores from"
}

"refuses a recovery target that isn't a timestamp": test.#ComponentRender & _cluster & {
	parameter: bootstrap: recovery: {objectStore: "s3-store", cluster: "old", targetTime: "yesterday"}
	expect: error: =~"targetTime"
}

"monitoring adds a PodMonitor on the cluster's metrics port": test.#ComponentRender & _cluster & {
	parameter: monitoring: true
	expect: outputs: "pod-monitor": {
		apiVersion: "monitoring.coreos.com/v1"
		kind:       "PodMonitor"
		metadata: {name: "orders-db", namespace: "shop"}
		spec: {
			selector: {
				matchLabels: {"cnpg.io/cluster": "orders-db"} @exact()
			}
			podMetricsEndpoints: [{port: "metrics"}] @exact()
		} @exact()
	}
}

"nodeSelector and tolerations go in the cluster's affinity": test.#ComponentRender & _cluster & {
	parameter: {
		nodeSelector: pool: "databases"
		tolerations: [{key: "databases", operator: "Exists", effect: "NoSchedule"}]
	}
	expect: output: spec: {
		affinity: {
			nodeSelector: pool: "databases"
			tolerations: [{key: "databases", operator: "Exists", effect: "NoSchedule"}]
		} @exact()
	}
}

// _observed is a cluster as the operator reports it.
_observed: {
	_phase:     *"Cluster in healthy state" | string
	_reason:    *"" | string
	_ready:     *"True" | string
	_readyN:    *1 | int
	_n:         *1 | int
	_archiving: *"" | string
	output: status: {
		phase: _phase
		if _reason != "" {phaseReason: _reason}
		instances:      _n
		readyInstances: _readyN
		currentPrimary: "orders-db-1"
		image:          "ghcr.io/cloudnative-pg/postgresql:18.7-202612070809-standard-trixie@sha256:1c9e"
		conditions: [
			{type: "Ready", status: _ready, reason: "ClusterIsReady", message: "Cluster is Ready", lastTransitionTime: "2026-12-11T10:00:00Z"},
			if _archiving != "" {type: "ContinuousArchiving", status: _archiving, reason: "ContinuousArchivingFailing", message: "unexpected failure invoking barman-cloud-wal-archive: exit status 4", lastTransitionTime: "2026-12-11T10:00:00Z"},
		]
		if _archiving == "True" {lastSuccessfulBackup: "2026-12-11T09:00:00Z"}
	}
}

"healthy once Ready, with the hosts and Secret an app needs": test.#ComponentStatus & _cluster & {
	parameter: {}
	observed: _observed
	expect: {
		healthy: true
		message: "1/1 instances ready, primary orders-db-1"
		details: {
			host:     "orders-db-rw.shop.svc"
			readHost: "orders-db-ro.shop.svc"
			secret:   "orders-db-app"
			primary:  "orders-db-1"
			image:    =~"postgresql:18\\.7"
		}
	}
}

"the initdb Secret is the one an app reads": test.#ComponentStatus & _cluster & {
	parameter: bootstrap: initdb: secret: "orders-db-owner"
	observed: _observed
	expect: details: secret: "orders-db-owner"
}

"unhealthy while failing over, with the operator's phase": test.#ComponentStatus & _cluster & {
	parameter: instances: 3
	observed: _observed & {_phase: "Failing over", _reason: "Failing over from orders-db-1 to orders-db-2", _ready: "False", _readyN: 2, _n: 3}
	expect: {
		healthy: false
		message: "Failing over: Failing over from orders-db-1 to orders-db-2 (2/3 instances ready)"
	}
}

"unhealthy when WAL archiving fails, saying why": test.#ComponentStatus & _cluster & {
	parameter: backup: objectStore: "s3-store"
	observed: _observed & {_archiving: "False"}
	expect: {
		healthy: false
		message: "WAL archiving to s3-store failing: unexpected failure invoking barman-cloud-wal-archive: exit status 4"
	}
}

"the last backup shows once archiving works": test.#ComponentStatus & _cluster & {
	parameter: backup: objectStore: "s3-store"
	observed: _observed & {_archiving: "True"}
	expect: {
		healthy: true
		details: lastBackup: "2026-12-11T09:00:00Z"
	}
}

"waiting for the operator before any status": test.#ComponentStatus & _cluster & {
	parameter: {}
	expect: {
		healthy: false
		message: "Waiting for CloudNativePG to report the cluster"
	}
}
