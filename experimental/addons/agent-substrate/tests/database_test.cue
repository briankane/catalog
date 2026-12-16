import "vela/test"

_db: addon: ".."

// By default the database is a CloudNativePG cluster in ate-system, set up as Agent Substrate's setup.sql sets up
// its own.

"a CloudNativePG cluster with the schema, its two roles and a login for each": test.#AddonRender & _db & {
	expect: components: "substrate-postgres": {
		type: "cloudnative-pg/v1alpha1/cluster"
		properties: {
			instances: 1
			storage: {size: "10Gi"} @exact()
			postInitSQL: [
				"CREATE ROLE \"substrate_owner\" NOLOGIN",
				"CREATE ROLE \"substrate_readwrite\" NOLOGIN",
				"CREATE SCHEMA \"substrate\" AUTHORIZATION \"substrate_owner\"",
				"REVOKE CREATE ON SCHEMA public FROM PUBLIC",
				"REVOKE ALL ON SCHEMA \"substrate\" FROM PUBLIC",
				"GRANT USAGE ON SCHEMA \"substrate\" TO \"substrate_readwrite\"",
				"ALTER DEFAULT PRIVILEGES FOR ROLE \"substrate_owner\" IN SCHEMA \"substrate\" GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO \"substrate_readwrite\"",
				"ALTER DEFAULT PRIVILEGES FOR ROLE \"substrate_owner\" IN SCHEMA \"substrate\" GRANT USAGE, SELECT, UPDATE ON SEQUENCES TO \"substrate_readwrite\"",
				"ALTER DEFAULT PRIVILEGES FOR ROLE \"substrate_owner\" IN SCHEMA \"substrate\" GRANT EXECUTE ON ROUTINES TO \"substrate_readwrite\"",
				"ALTER DEFAULT PRIVILEGES FOR ROLE \"substrate_owner\" IN SCHEMA \"substrate\" GRANT USAGE ON TYPES TO \"substrate_readwrite\"",
			] @exact()
			roles: [
				{name: "substrate_owner_user", inherit: false, inRoles: ["substrate_owner"], secret: "substrate-postgres-owner"},
				{name: "substrate_readwrite_user", inherit: false, inRoles: ["substrate_readwrite"], secret: "substrate-postgres-readwrite"},
			] @exact()
		}
	}
}

"the API server reads the connection strings from the cluster's role Secrets, and the bootstrap Job waits for them": test.#AddonRender & _db & {
	expect: components: substrate: properties: values: postgres: {
		ownerConnectionStringSecretRef: {name: "substrate-postgres-owner", key: "uri"}
		readWriteConnectionStringSecretRef: {name: "substrate-postgres-readwrite", key: "uri"}
	}
	expect: application: spec: {
		components: [{
			type: "task"
			properties: {
				env: [{name: "OWNER_SECRET", value: "substrate-postgres-owner"}, {name: "OWNER_KEY", value: "uri"}, {name: "READWRITE_SECRET", value: "substrate-postgres-readwrite"}, {name: "READWRITE_KEY", value: "uri"}] @contains()
			}
		}] @contains()
	}
}

"the database is admitted past ate-system's default deny, from its operator, its own instances and the API server": test.#AddonRender & _db & {
	expect: components: "substrate-postgres-network": {
		type: "k8s-objects"
		properties: {
			objects: [{
				apiVersion: "networking.k8s.io/v1"
				kind:       "NetworkPolicy"
				metadata: {name: "substrate-postgres", namespace: "ate-system"}
				spec: {
					podSelector: matchLabels: "cnpg.io/cluster": "substrate-postgres"
					policyTypes: ["Ingress"]
					ingress: [{
						from: [
							{podSelector: matchLabels: "cnpg.io/cluster": "substrate-postgres"},
							{podSelector: matchLabels: app: "ate-api-server"},
							{namespaceSelector: {}, podSelector: matchLabels: "app.kubernetes.io/name": "cloudnative-pg"},
						] @exact()
					}] @exact()
				}
			}] @exact()
		}
	}
}

"the database comes up in ate-system, after the namespace and ahead of the charts": test.#AddonRender & _db & {
	expect: application: spec: {
		workflow: steps: [_, _, {
			name: "namespace"
			properties: policies: ["agent-substrate-namespace", "deploy-agent-substrate"]
		}, {
			name: "database"
			properties: policies: ["agent-substrate-database", "deploy-agent-substrate-database"]
		}, {name: "deploy"}, _]
		policies: [
			{type: "override", name: "agent-substrate-namespace", properties: selector: ["agent-substrate-bootstrap-namespace"]},
			{type: "override", name: "agent-substrate-database", properties: selector: ["substrate-postgres-network", "substrate-postgres"]},
			{type: "topology", name: "deploy-agent-substrate-database", properties: {clusters: ["local"], namespace: "ate-system"}},
		] @contains()
	}
}

"the main deploy leaves the database to its own step": test.#AddonRender & _db & {
	expect: application: spec: {
		policies: [{
			name: "agent-substrate-components"
			properties: {
				selector: [=~"^substrate-postgres"] @contains() @not()
			}
		}] @contains()
	}
}

"the database follows the clusters named": test.#AddonRender & _db & {
	parameter: clusters: ["edge-1"]
	expect: application: spec: {
		policies: [{name: "deploy-agent-substrate-database", properties: {clusters: ["edge-1"], namespace: "ate-system"}}] @contains()
	}
}

"the crate places its definitions where the charts are, not the database": test.#AddonRender & _db & {
	expect: components: "crate-agent-substrate": _
}

"instances, volume size and class": test.#AddonRender & _db & {
	parameter: database: {instances: 3, storageSize: "50Gi", storageClass: "fast"}
	expect: components: "substrate-postgres": properties: {
		instances: 3
		storage: {size: "50Gi", class: "fast"} @exact()
	}
}

"other roles and schema reach the setup SQL and the logins": test.#AddonRender & _db & {
	parameter: database: {ownerRole: "ate_owner", readWriteRole: "ate_rw", schema: "ate"}
	expect: components: {
		"substrate-postgres": properties: {
			postInitSQL: [_, _, "CREATE SCHEMA \"ate\" AUTHORIZATION \"ate_owner\"", _, _, _, =~"^ALTER DEFAULT PRIVILEGES FOR ROLE \"ate_owner\" IN SCHEMA \"ate\" GRANT .* TO \"ate_rw\"$", _, _, _]
			roles: [{name: "ate_owner_user", inRoles: ["ate_owner"]}, {name: "ate_rw_user", inRoles: ["ate_rw"]}]
		}
		substrate: properties: values: postgres: {ownerRole: "ate_owner", readWriteRole: "ate_rw", schema: "ate"}
	}
}

"an external database makes no cluster, policy or step": test.#AddonRender & _db & {
	parameter: database: provider: "external"
	expect: application: spec: {
		components: [{name: =~"^substrate-postgres"}] @contains() @not()
		policies: [{name: =~"database"}] @contains() @not()
		workflow: {
			steps: [{name: "database"}] @contains() @not()
		}
	}
}

"an external database keeps nothing of a cluster": test.#AddonRender & _db & {
	parameter: database: provider: "external"
	expect: application: spec: {
		policies: [{name: "agent-substrate-bootstrap-clean-up", properties: {
			rules: [{selector: resourceTypes: ["Cluster"]}] @contains() @not()
		}}] @contains()
	}
}

"definitions alone make no database": test.#AddonRender & _db & {
	parameter: chartInstall: false
	expect: application: spec: {
		components: [{name: =~"^substrate-postgres"}] @contains() @not()
	}
}

"refuses an external database's Secret with CloudNativePG": test.#AddonRender & _db & {
	parameter: database: ownerSecret: "pg-owner"
	expect: error: =~"database.ownerSecret is for an external database"
}

"refuses an external database's read/write Secret with CloudNativePG": test.#AddonRender & _db & {
	parameter: database: readWriteSecret: "pg-rw"
	expect: error: =~"database.readWriteSecret is for an external database"
}

"refuses client certificates with CloudNativePG": test.#AddonRender & _db & {
	parameter: database: clientCertificates: true
	expect: error: =~"database.clientCertificates is for an external database"
}

"refuses a role that would fold to another name": test.#AddonRender & _db & {
	parameter: database: ownerRole: "Ate_Owner"
	expect: error: =~"ownerRole"
}

"enabling it enables the cloudnative-pg addon too": test.#AddonRender & _db & {
	expect: plan: {
		scenarios: "cloudnative-pg-database": true
		dependencies: [{name: "cloudnative-pg", version: ">=1.0.0"}]
	}
}

"an external database needs no cloudnative-pg addon": test.#AddonRender & _db & {
	parameter: database: provider: "external"
	expect: plan: {
		scenarios: "cloudnative-pg-database": false
		dependencies: [{name: "cloudnative-pg"}] @contains() @not()
	}
}
