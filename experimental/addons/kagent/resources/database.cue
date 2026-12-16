package main

// kagent 1.x's database, by default a PostgreSQL cluster in kagent's namespace from the cloudnative-pg addon, set up
// as kagent's setup.sql sets up its own: an owner role holding the schema and a read/write role given rights on what
// the owner makes, neither signing in, and a login user for each that holds no rights of its own. The operator makes
// the logins and a Job their passwords, each in a Secret whose uri is the connection string the controller reads.
// Line 0.10 has no such database: everything here is line 1.x's.
_database: {
	let DB = parameter.database
	let Cnpg = _one && (*DB.provider | "") == "cloudnative-pg"
	let Ext = *DB.external | {}
	let Name = "kagent-postgres"

	// The roles and schema, which an external database names and the cluster takes kagent's own for.
	let Roles = [if Cnpg {{ownerRole: "kagent_owner", readWriteRole: "kagent_readwrite", schema: "kagent", clientCertificate: false}}, Ext][0]
	roles: Roles
	owner: {
		secret: [if Cnpg {"\(Name)-owner"}, Ext.ownerSecret][0]
		key: [if Cnpg {"uri"}, "ownerConnectionString"][0]
	}
	readWrite: {
		secret: [if Cnpg {"\(Name)-readwrite"}, Ext.readWriteSecret][0]
		key: [if Cnpg {"uri"}, "readWriteConnectionString"][0]
	}

	if Cnpg && parameter.chartInstall {
		let Owner = "\"\(Roles.ownerRole)\""
		let ReadWrite = "\"\(Roles.readWriteRole)\""
		let Schema = "\"\(Roles.schema)\""
		let Grant = "ALTER DEFAULT PRIVILEGES FOR ROLE \(Owner) IN SCHEMA \(Schema) GRANT"

		cluster: {
			name: Name
			type: "cloudnative-pg/v1alpha1/cluster"
			properties: {
				instances: DB.instances
				storage: {
					size: DB.storageSize
					if DB.storageClass != _|_ {class: DB.storageClass}
				}
				postInitSQL: [
					"CREATE ROLE \(Owner) NOLOGIN",
					"CREATE ROLE \(ReadWrite) NOLOGIN",
					"CREATE SCHEMA \(Schema) AUTHORIZATION \(Owner)",
					"REVOKE CREATE ON SCHEMA public FROM PUBLIC",
					"REVOKE ALL ON SCHEMA \(Schema) FROM PUBLIC",
					"GRANT USAGE ON SCHEMA \(Schema) TO \(ReadWrite)",
					"\(Grant) SELECT, INSERT, UPDATE, DELETE ON TABLES TO \(ReadWrite)",
					"\(Grant) USAGE, SELECT, UPDATE ON SEQUENCES TO \(ReadWrite)",
					"\(Grant) EXECUTE ON ROUTINES TO \(ReadWrite)",
					"\(Grant) USAGE ON TYPES TO \(ReadWrite)",
					// Only a superuser may make the extension; memory's migrations then find it there.
					if parameter.memory {"CREATE EXTENSION IF NOT EXISTS vector"},
				]
				// Logins hold no rights of their own: each connection takes its role with SET ROLE.
				roles: [
					{name: "\(Roles.ownerRole)_user", inherit: false, inRoles: [Roles.ownerRole], secret: owner.secret},
					{name: "\(Roles.readWriteRole)_user", inherit: false, inRoles: [Roles.readWriteRole], secret: readWrite.secret},
				]
			}
		}

		components: [cluster]
		// Sessions, tasks and memory live in it: disabling the addon leaves it, as it leaves kagent's namespace,
		// and enabling it again takes it back.
		kept: {componentNames: [cluster.name], resourceTypes: ["Cluster"]}

		policies: [{
			// The cluster component renders into its Application's namespace, so this step's topology puts it in
			// kagent's.
			name: "deploy-kagent-database"
			type: "topology"
			properties: {
				clusters: [if parameter.clusters != _|_ {parameter.clusters}, ["local"]][0]
				namespace: parameter.namespace
			}
		}, {
			name: "kagent-database"
			type: "override"
			properties: selector: [cluster.name]
		}, {
			name: "kagent-database-keep"
			type: "garbage-collect"
			properties: rules: [{selector: kept, strategy: "never"}]
		}, {
			name: "kagent-database-take-over"
			type: "take-over"
			properties: rules: [{selector: kept}]
		}]
	}
}
