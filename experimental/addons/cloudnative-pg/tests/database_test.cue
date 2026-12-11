import "vela/test"

_db: {
	definition: "cloudnative-pg/v1alpha1/database"
	context: {name: "orders-api", namespace: "shop", appName: "shop"}
}

"a database named for the component, owned by a role with a generated password": test.#ComponentRender & _db & {
	parameter: cluster: "orders-db"
	expect: {
		output: {
			apiVersion: "postgresql.cnpg.io/v1"
			kind:       "Database"
			metadata: {name: "orders-api", namespace: "shop"}
			spec: {
				cluster: {name: "orders-db"} @exact()
				name:                  "orders_api"
				owner:                 "orders_api"
				ensure:                "present"
				databaseReclaimPolicy: "retain"
				extensions?:           _|_
				schemas?:              _|_
			} @exact()
		}
		outputs: owner: {
			apiVersion: "postgresql.cnpg.io/v1"
			kind:       "DatabaseRole"
			metadata: {name: "orders-api-owner", namespace: "shop"}
			spec: {
				cluster: {name: "orders-db"} @exact()
				name:                      "orders_api"
				login:                     true
				ensure:                    "present"
				databaseRoleReclaimPolicy: "retain"
				password: {mode: "generate"} @exact()
			} @exact()
		}
	}
}

"a database and owner named, a rotated password, extensions and schemas": test.#ComponentRender & _db & {
	parameter: {
		cluster: "orders-db"
		name:    "orders"
		owner: {name: "orders_owner", rotate: "720h"}
		extensions: [{name: "pg_trgm"}, {name: "vector", version: "0.8.0"}]
		schemas: ["billing"]
		reclaim: "delete"
	}
	expect: {
		output: spec: {
			name:                  "orders"
			owner:                 "orders_owner"
			databaseReclaimPolicy: "delete"
			extensions: [{name: "pg_trgm", ensure: "present"} @exact(), {name: "vector", version: "0.8.0", ensure: "present"} @exact()] @exact()
			schemas: [{name: "billing", owner: "orders_owner", ensure: "present"} @exact()] @exact()
		}
		outputs: owner: spec: {
			name:                      "orders_owner"
			databaseRoleReclaimPolicy: "delete"
			password: {mode: "generate", duration: "720h"} @exact()
		}
	}
}

"refuses a rotation the operator can't read": test.#ComponentRender & _db & {
	parameter: {cluster: "orders-db", owner: rotate: "monthly"}
	expect: error: =~"monthly"
}

"refuses a database name Postgres reserves": test.#ComponentRender & _db & {
	parameter: {cluster: "orders-db", name: "postgres"}
	expect: error: =~"postgres, template0 and template1 belong to the cluster"
}

_applied: {
	_db:   *true | bool
	_role: *true | bool
	output: status: {
		applied: _db
		if !_db {message: "while creating database: role \"orders_api\" does not exist"}
	}
	outputs: owner: status: {
		applied: _role
		if !_role {message: "the cluster orders-db is not ready"}
		password: secretName: "orders-api-owner-password"
	}
}

"healthy once both are applied, naming the Secret and host": test.#ComponentStatus & _db & {
	parameter: cluster: "orders-db"
	observed: _applied
	expect: {
		healthy: true
		message: "Database orders_api, owned by orders_api"
		details: {
			database: "orders_api"
			owner:    "orders_api"
			secret:   "orders-api-owner-password"
			host:     "orders-db-rw.shop.svc"
		}
	}
}

"unhealthy with the role's message while the role waits": test.#ComponentStatus & _db & {
	parameter: cluster: "orders-db"
	observed: _applied & {_role: false, _db: false}
	expect: {
		healthy: false
		message: "Role orders_api: the cluster orders-db is not ready"
	}
}

"unhealthy with the database's message": test.#ComponentStatus & _db & {
	parameter: cluster: "orders-db"
	observed: _applied & {_db: false}
	expect: {
		healthy: false
		message: "Database orders_api: while creating database: role \"orders_api\" does not exist"
	}
}

"waiting before the operator reports": test.#ComponentStatus & _db & {
	parameter: cluster: "orders-db"
	expect: {
		healthy: false
		message: "Waiting for CloudNativePG to apply database orders_api"
	}
}
