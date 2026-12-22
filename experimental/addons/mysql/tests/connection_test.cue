import "vela/test"

_conn: {
	definition: "mysql/v1alpha1/connection"
	crds: ["crds/mysql.yaml"]
	context: {name: "app", namespace: "shop"}
}

// _db is a cluster another Application made, as the operator reports it.
_db: {
	_ns:    *"shop" | string
	_size:  *3 | int
	_state: *"ready" | string
	out: {
		apiVersion: "ps.percona.com/v1"
		kind:       "PerconaServerMySQL"
		metadata: {name: "shop-db", namespace: _ns}
		spec: {
			sslSecretName: "shop-db-ssl"
			mysql: size: _size
			users: [{name: "shop", dbs: ["shop"], passwordSecretRef: {name: "shop-db-shop", key: "password"}}, {name: "reports", dbs: ["orders", "shop"], passwordSecretRef: {name: "reports-login", key: "password"}}]
		}
		status: {state: _state, mysql: version: "8.4.11-11"}
	}
}

"how to reach a cluster, and the name of each user's Secret": test.#SourceExec & _conn & {
	parameter: name: "shop-db"
	resources: [_db.out]
	expect: output: {
		name:      "shop-db"
		namespace: "shop"
		host:      "shop-db-haproxy.shop.svc"
		port:      3306
		readPort:  3307
		user:      "shop"
		database:  "shop"
		secret:    "shop-db-shop"
		secrets: {shop: "shop-db-shop", reports: "reports-login"} @exact()
		caSecret: "shop-db-ssl"
		version:  "8.4.11-11"
		ready:    true
	} @exact()
}

"user picks another, with its own Secret and database": test.#SourceExec & _conn & {
	parameter: {name: "shop-db", user: "reports"}
	resources: [_db.out]
	expect: output: {user: "reports", database: "orders", secret: "reports-login"}
}

"fails on a user the cluster doesn't have, naming it": test.#SourceExec & _conn & {
	parameter: {name: "shop-db", user: "nobody"}
	resources: [_db.out]
	expect: error: =~"shop-db has no user nobody"
}

"a cluster in another namespace": test.#SourceExec & _conn & {
	parameter: {name: "shop-db", namespace: "mysql"}
	resources: [(_db & {_ns: "mysql"}).out]
	expect: output: {namespace: "mysql", host: "shop-db-haproxy.mysql.svc"}
}

"one instance takes reads on the primary's port, as no standby serves the other": test.#SourceExec & _conn & {
	parameter: name: "shop-db"
	resources: [(_db & {_size: 1}).out]
	expect: output: readPort: 3306
}

"not ready until the operator says so": test.#SourceExec & _conn & {
	parameter: name: "shop-db"
	resources: [(_db & {_state: "initializing"}).out]
	expect: output: ready: false
}

"not ready, with no users, before the operator reports anything": test.#SourceExec & _conn & {
	parameter: name: "shop-db"
	resources: [{apiVersion: "ps.percona.com/v1", kind: "PerconaServerMySQL", metadata: {name: "shop-db", namespace: "shop"}, spec: mysql: size: 3}]
	expect: output: {ready: false, version: "", user: "", database: "", secret: "", secrets: {} @exact()}
}

"reads nothing but the cluster": test.#SourceExec & _conn & {
	parameter: name: "shop-db"
	resources: [_db.out]
	expect: calls: "vela/kube": "#Get": [{$params: resource: {apiVersion: "ps.percona.com/v1", kind: "PerconaServerMySQL", metadata: {name: "shop-db", namespace: "shop"}}}] @exact()
}

"fails on a cluster that doesn't exist": test.#SourceExec & _conn & {
	parameter: name: "nope"
	expect: error: _
}
