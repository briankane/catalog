import "vela/test"

_cluster: {
	definition: "../crates/clickhouse/v1alpha1/definitions/cluster"
	context: {name: "events", namespace: "shop"}
	parameter: passwordSecret: name: "events-password"
}

"a one-replica ClickHouse with its Keeper, the default user's password read from a Secret": test.#ComponentRender & _cluster & {
	expect: {
		output: {
			apiVersion: "clickhouse.com/v1alpha1"
			kind:       "ClickHouseCluster"
			metadata: name: "events"
			spec: {
				replicas: 1
				shards:   1
				keeperClusterRef: name: "events-keeper"
				settings: defaultUserPassword: secret: {name: "events-password", key: "password"}
				externalSecret: {name: "events-password", policy: "Manage"}
				dataVolumeClaimSpec: {accessModes: ["ReadWriteOnce"], resources: requests: storage: "10Gi"}
				containerTemplate: resources: {requests: {cpu: "500m", memory: "2Gi"}, limits: memory: "2Gi"}
			}
		}
		outputs: keeper: {
			apiVersion: "clickhouse.com/v1alpha1"
			kind:       "KeeperCluster"
			metadata: name: "events-keeper"
			spec: {replicas: 1, dataVolumeClaimSpec: resources: requests: storage: "5Gi"}
		}
	}
}

"replicas and shards, a quorum of Keepers, a storage class and a ClickHouse version": test.#ComponentRender & _cluster & {
	parameter: {
		replicas: 2
		shards:   3
		version:  "25.8"
		storage: {size: "100Gi", class: "fast"}
		keeper: replicas: 3
		passwordSecret: key: "admin"
	}
	expect: {
		output: spec: {
			replicas: 2
			shards:   3
			containerTemplate: image: tag: "25.8"
			dataVolumeClaimSpec: {storageClassName: "fast", resources: requests: storage: "100Gi"}
			settings: defaultUserPassword: secret: key: "admin"
		}
		outputs: keeper: spec: replicas: 3
	}
}

"the operator's keys can go in a Secret of their own": test.#ComponentRender & _cluster & {
	parameter: keysSecret: "events-keys"
	expect: output: spec: externalSecret: {name: "events-keys", policy: "Manage"}
}

"refuses an even number of Keepers, which can't keep a quorum any better than one fewer": test.#ComponentRender & _cluster & {
	parameter: keeper: replicas: 2
	expect: error: =~"replicas"
}

"ready once ClickHouse and its Keeper both report Ready": test.#ComponentStatus & _cluster & {
	observed: {
		output: status: {readyReplicas: 1, version: "25.8.1.1", conditions: [{type: "Ready", status: "True"}]}
		outputs: keeper: status: conditions: [{type: "Ready", status: "True"}]
	}
	expect: {
		healthy: true
		message: "Ready"
		details: {host: "events-clickhouse-headless.shop", http: "8123", native: "9000", version: "25.8.1.1"}
	}
}

"not ready while the Keeper isn't, which says why": test.#ComponentStatus & _cluster & {
	observed: {
		output: status: conditions: [{type: "Ready", status: "True"}]
		outputs: keeper: status: conditions: [{type: "Ready", status: "False", message: "waiting for quorum"}]
	}
	expect: {healthy: false, message: "Keeper: waiting for quorum"}
}

"not ready while ClickHouse isn't, which says why": test.#ComponentStatus & _cluster & {
	observed: {
		output: status: conditions: [{type: "Ready", status: "False", reason: "SecretNotFound", message: "secret events-password not found"}]
		outputs: keeper: status: conditions: [{type: "Ready", status: "True"}]
	}
	expect: {healthy: false, message: "secret events-password not found"}
}

"not ready before the operator has looked at it": test.#ComponentStatus & _cluster & {
	expect: {healthy: false, message: "Waiting for the ClickHouse operator"}
}
