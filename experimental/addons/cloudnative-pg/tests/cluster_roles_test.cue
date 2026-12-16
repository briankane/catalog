import "vela/test"

_roles: {
	definition: "cloudnative-pg/v1alpha1/cluster"
	context: {name: "orders-db", namespace: "shop", appName: "shop"}
}

// A schema owned by a group role, a read-write group role given rights on what the owner makes, and a sign-in user
// for each: the shape Agent Substrate and kagent ask for.
_schemaRoles: parameter: {
	postInitSQL: [
		"CREATE ROLE orders_owner NOLOGIN",
		"CREATE ROLE orders_rw NOLOGIN",
		"CREATE SCHEMA orders AUTHORIZATION orders_owner",
		"ALTER DEFAULT PRIVILEGES FOR ROLE orders_owner IN SCHEMA orders GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO orders_rw",
	]
	roles: [
		{name: "orders_owner_user", inherit: false, inRoles: ["orders_owner"]},
		{name: "orders_rw_user", inherit: false, inRoles: ["orders_rw"], secret: "orders-readwrite"},
	]
}

"sign-in roles are made with the database and may connect to it, then setup SQL runs, and the operator keeps the roles with their own Secrets": test.#ComponentRender & _roles & _schemaRoles & {
	expect: output: spec: {
		bootstrap: {
			initdb: {
				database: "app"
				owner:    "app"
				postInitApplicationSQL: [
					"CREATE ROLE \"orders_owner_user\" LOGIN NOINHERIT",
					"GRANT CONNECT ON DATABASE \"app\" TO \"orders_owner_user\"",
					"CREATE ROLE \"orders_rw_user\" LOGIN NOINHERIT",
					"GRANT CONNECT ON DATABASE \"app\" TO \"orders_rw_user\"",
					"CREATE ROLE orders_owner NOLOGIN",
					"CREATE ROLE orders_rw NOLOGIN",
					"CREATE SCHEMA orders AUTHORIZATION orders_owner",
					=~"^ALTER DEFAULT PRIVILEGES FOR ROLE orders_owner",
				]
			} @exact()
		}
		managed: {
			roles: [
				{
					name:    "orders_owner_user"
					ensure:  "present"
					login:   true
					inherit: false
					inRoles: ["orders_owner"]
					passwordSecret: {name: "orders-db-orders-owner-user"} @exact()
				},
				{
					name:    "orders_rw_user"
					ensure:  "present"
					login:   true
					inherit: false
					inRoles: ["orders_rw"]
					passwordSecret: {name: "orders-readwrite"} @exact()
				},
			] @exact()
		}
	}
}

"a Job makes each sign-in role's Secret once, with the connection string to the app database": test.#ComponentRender & _roles & _schemaRoles & {
	expect: outputs: "roles-job": {
		apiVersion: "batch/v1"
		kind:       "Job"
		metadata: {name: =~"^orders-db-roles-[0-9a-f]{10}$", namespace: "shop", finalizers: ["foregroundDeletion"]}
		spec: {
			backoffLimit: 1000
			template: spec: {
				serviceAccountName: "orders-db-roles"
				containers: [{
					command: ["sh", "-c", =~"(?s)make orders-db-orders-owner-user orders_owner_user\nmake orders-readwrite orders_rw_user$"]
					env: [
						{name: "HOME", value: "/tmp"},
						{name: "TMPDIR", value: "/tmp"},
						{name: "POD_NAMESPACE", valueFrom: fieldRef: fieldPath: "metadata.namespace"},
						{name: "HOST", value: "orders-db-rw.shop.svc"},
						{name: "DATABASE", value: "app"},
					] @exact()
				}]
			}
		}
	}
}

"the Job's script makes the password and connection string itself, and keeps a Secret that is there": test.#ComponentRender & _roles & _schemaRoles & {
	expect: outputs: "roles-job": spec: template: spec: containers: [{
		command: [_, _, =~"(?s)get secret \"\\$1\".*kept: \\$1.*head -c 1024 /dev/urandom \\| tr -dc 'A-Za-z0-9' \\| head -c 32.*postgresql://%s:%s@%s:5432/%s\\?sslmode=require.*--type=kubernetes.io/basic-auth.*cnpg.io/reload=true"]
	}]
}

"the Job may read only the Secrets it makes": test.#ComponentRender & _roles & _schemaRoles & {
	expect: outputs: {
		"roles-account": {kind: "ServiceAccount", metadata: {name: "orders-db-roles", namespace: "shop"}}
		"roles-role": {
			kind: "Role"
			metadata: {name: "orders-db-roles", namespace: "shop"}
			rules: [
				{apiGroups: [""], resources: ["secrets"], verbs: ["create"]},
				{apiGroups: [""], resources: ["secrets"], resourceNames: ["orders-db-orders-owner-user", "orders-readwrite"], verbs: ["get"]},
			] @exact()
		}
		"roles-binding": {
			roleRef: name: "orders-db-roles"
			subjects: [{kind: "ServiceAccount", name: "orders-db-roles", namespace: "shop"}] @exact()
		}
	}
}

"a group role has no password, Secret or Job, and nothing runs for it as the cluster is made": test.#ComponentRender & _roles & {
	parameter: roles: [{name: "readers", login: false}]
	expect: {
		output: spec: bootstrap: initdb: postInitApplicationSQL?: _|_
		output: spec: managed: {
			roles: [{name: "readers", ensure: "present", login: false, inherit: true, passwordSecret?: _|_}] @exact()
		}
		outputs: {
			"roles-job"?:     _|_
			"roles-account"?: _|_
			"roles-role"?:    _|_
			"roles-binding"?: _|_
		}
	}
}

"no roles, no managed roles and no Job": test.#ComponentRender & _roles & {
	parameter: {}
	expect: {
		output: spec: {
			managed?: _|_
			bootstrap: initdb: postInitApplicationSQL?: _|_
		}
		outputs: "roles-job"?: _|_
	}
}

"refuses a role listed twice": test.#ComponentRender & _roles & {
	parameter: roles: [{name: "orders"}, {name: "orders", login: false}]
	expect: error: =~"roles: orders is listed twice"
}

"refuses CloudNativePG's own roles": test.#ComponentRender & _roles & {
	parameter: roles: [{name: "streaming_replica"}]
	expect: error: =~"roles: streaming_replica is CloudNativePG's own"
}

"refuses the app owner as a managed role": test.#ComponentRender & _roles & {
	parameter: roles: [{name: "app"}]
	expect: error: =~"roles: app is CloudNativePG's own"
}

"refuses a Secret for a role that can't sign in": test.#ComponentRender & _roles & {
	parameter: roles: [{name: "readers", login: false, secret: "readers"}]
	expect: error: =~"roles: readers can't sign in, so it has no Secret"
}

"refuses two roles sharing a Secret": test.#ComponentRender & _roles & {
	parameter: roles: [{name: "a", secret: "shared"}, {name: "b", secret: "shared"}]
	expect: error: =~"roles: a and b both use Secret shared"
}

"refuses setup SQL on a cluster restored from backups": test.#ComponentRender & _roles & {
	parameter: {
		bootstrap: recovery: {objectStore: "s3-store", cluster: "orders-db-old"}
		postInitSQL: ["CREATE ROLE readers NOLOGIN"]
	}
	expect: error: =~"postInitSQL runs only when a new database is made"
}

"refuses a role name Postgres would fold or quote": test.#ComponentRender & _roles & {
	parameter: roles: [{name: "Orders-User"}]
	expect: error: =~"name"
}

// _rolesObserved is a cluster as the operator reports it, with two managed roles.
_rolesObserved: {
	_reconciled: *["orders_owner_user", "orders_rw_user"] | [...string]
	_cannot: *{} | {...}
	output: status: {
		phase:          "Cluster in healthy state"
		instances:      1
		readyInstances: 1
		currentPrimary: "orders-db-1"
		conditions: [{type: "Ready", status: "True", reason: "ClusterIsReady", message: "Cluster is Ready", lastTransitionTime: "2026-12-16T10:00:00Z"}]
		managedRolesStatus: byStatus: reconciled: _reconciled
		if len(_cannot) > 0 {managedRolesStatus: cannotReconcile: _cannot}
	}
}

"healthy once every managed role is in place": test.#ComponentStatus & _roles & _schemaRoles & {
	observed: _rolesObserved
	expect: {
		healthy: true
		message: "1/1 instances ready, primary orders-db-1"
	}
}

"unhealthy while a role waits, naming it": test.#ComponentStatus & _roles & _schemaRoles & {
	observed: _rolesObserved & {_reconciled: ["orders_owner_user"]}
	expect: {
		healthy: false
		message: "1/1 instances ready, waiting for role orders_rw_user"
	}
}

"unhealthy when the operator can't make a role, saying why": test.#ComponentStatus & _roles & _schemaRoles & {
	observed: _rolesObserved & {
		_reconciled: ["orders_owner_user"]
		_cannot: orders_rw_user: ["role \"orders_rw\" does not exist"]
	}
	expect: {
		healthy: false
		message: "role orders_rw_user: role \"orders_rw\" does not exist"
	}
}

"the connection strings name the app database the cluster makes": test.#ComponentRender & _roles & {
	parameter: {
		bootstrap: initdb: {database: "orders", owner: "orders"}
		roles: [{name: "orders_rw_user"}]
	}
	expect: outputs: "roles-job": spec: template: spec: containers: [{
		env: [_, _, _, {name: "HOST", value: "orders-db-rw.shop.svc"}, {name: "DATABASE", value: "orders"}]
	}]
}

"a sign-in role that inherits is made so, and connects to the app database the cluster makes": test.#ComponentRender & _roles & {
	parameter: {
		bootstrap: initdb: {database: "orders", owner: "orders"}
		roles: [{name: "reporting"}]
	}
	expect: output: spec: bootstrap: initdb: {
		postInitApplicationSQL: [
			"CREATE ROLE \"reporting\" LOGIN INHERIT",
			"GRANT CONNECT ON DATABASE \"orders\" TO \"reporting\"",
		] @exact()
	}
}

"a cluster restored from backups makes no roles as it starts": test.#ComponentRender & _roles & {
	parameter: {
		bootstrap: recovery: {objectStore: "s3-store", cluster: "orders-db-old"}
		roles: [{name: "reporting"}]
	}
	expect: output: spec: {
		bootstrap: initdb?: _|_
		managed: roles: [{name: "reporting"}]
	}
}
