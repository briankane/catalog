import "vela/test"

_conn: {
	definition: "cloudnative-pg/v1alpha1/connection"
	crds: ["crds/clusters.yaml"]
	context: {name: "db", namespace: "shop"}
}

// _pg is a Cluster another Application made, as the operator reports it.
_pg: {
	_name: *"orders-db" | string
	_ns:   *"shop" | string
	_initdb: *{database: "app", owner: "app"} | {...}
	_ready: *"True" | string
	out: {
		apiVersion: "postgresql.cnpg.io/v1"
		kind:       "Cluster"
		metadata: {name: _name, namespace: _ns}
		spec: {
			instances: 3
			imageCatalogRef: {apiGroup: "postgresql.cnpg.io", kind: "ClusterImageCatalog", name: "cloudnative-pg", major: 18}
			storage: size:     "10Gi"
			bootstrap: initdb: _initdb
		}
		status: {
			phase:          "Cluster in healthy state"
			currentPrimary: "\(_name)-1"
			conditions: [{type: "Ready", status: _ready, reason: "ClusterIsReady", message: "Cluster is Ready", lastTransitionTime: "2026-12-11T10:00:00Z"}]
		}
	}
}

"how to reach a cluster, and the name of its app Secret": test.#SourceExec & _conn & {
	parameter: name: "orders-db"
	resources: [_pg.out]
	expect: {
		output: {
			name:      "orders-db"
			namespace: "shop"
			host:      "orders-db-rw.shop.svc"
			readHost:  "orders-db-ro.shop.svc"
			port:      5432
			database:  "app"
			owner:     "app"
			secret:    "orders-db-app"
			version:   18
			ready:     true
			primary:   "orders-db-1"
		} @exact()
		calls: "vela/kube": "#Get": [{$params: {resource: {kind: "Cluster", metadata: {name: "orders-db", namespace: "shop"}}}}]
	}
}

"a cluster in another namespace, with its own database and Secret": test.#SourceExec & _conn & {
	parameter: {name: "orders-db", namespace: "data"}
	resources: [(_pg & {_ns: "data", _initdb: {database: "orders", owner: "orders", secret: name: "orders-owner"}}).out]
	expect: output: {
		namespace: "data"
		host:      "orders-db-rw.data.svc"
		database:  "orders"
		owner:     "orders"
		secret:    "orders-owner"
	}
}

"not ready says so rather than failing": test.#SourceExec & _conn & {
	parameter: name: "orders-db"
	resources: [(_pg & {_ready: "False"}).out]
	expect: output: ready: false
}

"a cluster that isn't there is an error naming it": test.#SourceExec & _conn & {
	parameter: name: "orders-db"
	resources: []
	expect: error: =~"orders-db"
}

"a cluster restored from backups reads as the app database and its Secret": test.#SourceExec & _conn & {
	parameter: name: "orders-db"
	resources: [{
		apiVersion: "postgresql.cnpg.io/v1"
		kind:       "Cluster"
		metadata: {name: "orders-db", namespace: "shop"}
		spec: {
			instances: 1
			storage: size: "10Gi"
			bootstrap: recovery: source: "origin"
		}
	}]
	expect: output: {database: "app", owner: "app", secret: "orders-db-app"}
}

"a cluster as the operator stores it, its database and owner both set": test.#SourceExec & _conn & {
	parameter: name: "orders-db"
	resources: [(_pg & {_initdb: {database: "orders", owner: "orders", encoding: "UTF8", localeCType: "C", localeCollate: "C"}}).out]
	expect: output: {database: "orders", owner: "orders", secret: "orders-db-app"}
}

"an owner left out is the database's": test.#SourceExec & _conn & {
	parameter: name: "orders-db"
	resources: [(_pg & {_initdb: {database: "orders"}}).out]
	expect: output: {database: "orders", owner: "orders"}
}
