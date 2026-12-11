import "vela/test"

_pooler: {
	definition: "cloudnative-pg/v1alpha1/pooler"
	context: {name: "orders-db", namespace: "shop", appName: "shop"}
	workload: {apiVersion: "postgresql.cnpg.io/v1", kind: "Cluster", metadata: name: "orders-db"}
}

"a session-pooling PgBouncer in front of the primary, from the addon's catalog": test.#TraitRender & _pooler & {
	parameter: {}
	expect: outputs: pooler: {
		apiVersion: "postgresql.cnpg.io/v1"
		kind:       "Pooler"
		metadata: {name: "orders-db-pooler-rw", namespace: "shop"}
		spec: {
			cluster: {name: "orders-db"} @exact()
			instances: 1
			type:      "rw"
			pgbouncer: {
				poolMode: "session"
				imageCatalogRef: {apiGroup: "postgresql.cnpg.io", kind: "ClusterImageCatalog", name: "cloudnative-pg", key: "pgbouncer"} @exact()
				parameters?: _|_
			} @exact()
		} @exact()
	}
}

"a transaction pool over the replicas, with PgBouncer settings": test.#TraitRender & _pooler & {
	parameter: {type: "ro", instances: 2, poolMode: "transaction", parameters: {max_client_conn: "1000", default_pool_size: "20"}}
	expect: outputs: pooler: {
		metadata: name: "orders-db-pooler-ro"
		spec: {
			instances: 2
			type:      "ro"
			pgbouncer: {poolMode: "transaction", parameters: {max_client_conn: "1000", default_pool_size: "20"} @exact()}
		}
	}
}

"monitoring adds a PodMonitor on the pooler's pods": test.#TraitRender & _pooler & {
	parameter: monitoring: true
	expect: outputs: "pooler-monitor": {
		apiVersion: "monitoring.coreos.com/v1"
		kind:       "PodMonitor"
		metadata: {name: "orders-db-pooler-rw", namespace: "shop"}
		spec: {
			selector: {
				matchLabels: {"cnpg.io/poolerName": "orders-db-pooler-rw"} @exact()
			}
			podMetricsEndpoints: [{port: "metrics"}] @exact()
		} @exact()
	}
}

"healthy once active, naming its host": test.#TraitStatus & _pooler & {
	parameter: {}
	observed: outputs: pooler: status: {phase: "active", instances: 1, image: "ghcr.io/cloudnative-pg/pgbouncer:1.26.1"}
	expect: {
		healthy: true
		message: "PgBouncer in session mode, 1 instance, at orders-db-pooler-rw.shop.svc"
		details: host: "orders-db-pooler-rw.shop.svc"
	}
}

"unhealthy with the operator's reason when it fails": test.#TraitStatus & _pooler & {
	parameter: {}
	observed: outputs: pooler: status: {phase: "failed", phaseReason: "cannot resolve image catalog entry pgbouncer"}
	expect: {
		healthy: false
		message: "Pooler failed: cannot resolve image catalog entry pgbouncer"
	}
}

"unhealthy with a validation error": test.#TraitStatus & _pooler & {
	parameter: {}
	observed: outputs: pooler: status: error: "spec.instances: must be positive"
	expect: {
		healthy: false
		message: "Pooler refused: spec.instances: must be positive"
	}
}

"waiting before the operator reports": test.#TraitStatus & _pooler & {
	parameter: {}
	expect: {
		healthy: false
		message: "Waiting for CloudNativePG to start the pooler"
	}
}
