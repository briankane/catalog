import "vela/test"

_db1: {
	addon: ".."
	parameter: line: "1.x"
}

"line 1.x makes a CloudNativePG cluster with kagent's schema, its two roles and a login for each": test.#AddonRender & _db1 & {
	expect: components: "kagent-postgres": {
		type: "cloudnative-pg/v1alpha1/cluster"
		properties: {
			instances: 1
			storage: {size: "10Gi"} @exact()
			postInitSQL: [
				"CREATE ROLE \"kagent_owner\" NOLOGIN",
				"CREATE ROLE \"kagent_readwrite\" NOLOGIN",
				"CREATE SCHEMA \"kagent\" AUTHORIZATION \"kagent_owner\"",
				"REVOKE CREATE ON SCHEMA public FROM PUBLIC",
				"REVOKE ALL ON SCHEMA \"kagent\" FROM PUBLIC",
				"GRANT USAGE ON SCHEMA \"kagent\" TO \"kagent_readwrite\"",
				"ALTER DEFAULT PRIVILEGES FOR ROLE \"kagent_owner\" IN SCHEMA \"kagent\" GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO \"kagent_readwrite\"",
				"ALTER DEFAULT PRIVILEGES FOR ROLE \"kagent_owner\" IN SCHEMA \"kagent\" GRANT USAGE, SELECT, UPDATE ON SEQUENCES TO \"kagent_readwrite\"",
				"ALTER DEFAULT PRIVILEGES FOR ROLE \"kagent_owner\" IN SCHEMA \"kagent\" GRANT EXECUTE ON ROUTINES TO \"kagent_readwrite\"",
				"ALTER DEFAULT PRIVILEGES FOR ROLE \"kagent_owner\" IN SCHEMA \"kagent\" GRANT USAGE ON TYPES TO \"kagent_readwrite\"",
			] @exact()
			roles: [
				{name: "kagent_owner_user", inherit: false, inRoles: ["kagent_owner"], secret: "kagent-postgres-owner"},
				{name: "kagent_readwrite_user", inherit: false, inRoles: ["kagent_readwrite"], secret: "kagent-postgres-readwrite"},
			] @exact()
		}
	}
}

"line 1.x's memory makes the vector extension as the cluster starts": test.#AddonRender & _db1 & {
	parameter: memory: true
	expect: components: "kagent-postgres": properties: postInitSQL: [_, _, _, _, _, _, _, _, _, _, "CREATE EXTENSION IF NOT EXISTS vector"]
}

"the cluster comes up in kagent's namespace, after the namespace and ahead of kagent": test.#AddonRender & _db1 & {
	expect: application: spec: {
		policies: [
			{type: "override", name: "kagent-namespace-only", properties: selector: ["kagent-namespace"]},
			{type: "override", name: "kagent-database", properties: selector: ["kagent-postgres"]},
			{type: "topology", name: "deploy-kagent-database", properties: {clusters: ["local"], namespace: "kagent"}},
		] @contains()
	}
}

"the main deploy leaves the database to its own step": test.#AddonRender & _db1 & {
	expect: application: spec: {
		policies: [{
			name: "kagent-components"
			properties: {
				selector: ["kagent-postgres"] @contains() @not()
			}
		}] @contains()
	}
}

"disabling the addon keeps the database, and enabling it again takes it back": test.#AddonRender & _db1 & {
	expect: application: spec: {
		policies: [
			{type: "garbage-collect", name: "kagent-database-keep", properties: rules: [{selector: {componentNames: ["kagent-postgres"], resourceTypes: ["Cluster"]}, strategy: "never"}]},
			{type: "take-over", name: "kagent-database-take-over", properties: rules: [{selector: {componentNames: ["kagent-postgres"], resourceTypes: ["Cluster"]}}]},
		] @contains()
	}
}

"instances, volume size and class": test.#AddonRender & _db1 & {
	parameter: database: {instances: 3, storageSize: "50Gi", storageClass: "fast"}
	expect: components: "kagent-postgres": properties: {
		instances: 3
		storage: {size: "50Gi", class: "fast"} @exact()
	}
}

"enabling line 1.x enables the cloudnative-pg addon too": test.#AddonRender & _db1 & {
	expect: plan: {
		dependencies: [{name: "cloudnative-pg", version: ">=1.0.0"}] @contains()
	}
}

"an external database makes no cluster": test.#AddonRender & _db1 & {
	parameter: database: provider: "external"
	expect: {
		application: spec: {
			components: [{name: "kagent-postgres"}] @contains() @not()
			workflow: {
				steps: [{name: "database"}] @contains() @not()
			}
			policies: [{name: =~"database"}] @contains() @not()
		}
		components: kagent: properties: values: database: postgres: ownerConnectionStringSecretRef: {name: "kagent-postgres-owner", key: "ownerConnectionString"}
	}
}

"line 0.10 makes no CloudNativePG cluster": test.#AddonRender & {
	addon: ".."
	expect: {
		application: spec: {
			components: [{name: "kagent-postgres"}] @contains() @not()
		}
		plan: dependencies?: _|_
	}
}

"definitions alone make no database": test.#AddonRender & _db1 & {
	parameter: chartInstall: false
	expect: application: spec: {
		components: [{name: "kagent-postgres"}] @contains() @not()
	}
}

"refuses an external database's Secrets with CloudNativePG": test.#AddonRender & _db1 & {
	parameter: database: external: ownerSecret: "pg-owner"
	expect: error: =~"database.external is for an external database"
}
