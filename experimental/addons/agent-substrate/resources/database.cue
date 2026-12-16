package main

// The database, by default a PostgreSQL cluster in ate-system from the cloudnative-pg addon, set up as Agent
// Substrate's setup.sql sets up its own: an owner role holding the schema and a read/write role given rights on what
// the owner makes, neither signing in, and a login user for each that holds no rights of its own. The operator makes
// the logins and a Job their passwords, each in a Secret whose uri is the connection string the API server reads.
_database: {
	let DB = parameter.database
	let Cnpg = DB.provider == "cloudnative-pg"
	let Name = "substrate-postgres"

	// What the API server reads its connection strings from.
	owner: {
		secret: [if Cnpg {"\(Name)-owner"}, DB.ownerSecret][0]
		key: [if Cnpg {"uri"}, "ownerConnectionString"][0]
	}
	readWrite: {
		secret: [if Cnpg {"\(Name)-readwrite"}, DB.readWriteSecret][0]
		key: [if Cnpg {"uri"}, "readWriteConnectionString"][0]
	}

	if Cnpg && parameter.chartInstall {
		// Identifiers are quoted, as the operator quotes the roles it makes.
		let Owner = "\"\(DB.ownerRole)\""
		let ReadWrite = "\"\(DB.readWriteRole)\""
		let Schema = "\"\(DB.schema)\""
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
				]
				// Logins hold no rights of their own: each connection takes its role with SET ROLE.
				roles: [
					{name: "\(DB.ownerRole)_user", inherit: false, inRoles: [DB.ownerRole], secret: owner.secret},
					{name: "\(DB.readWriteRole)_user", inherit: false, inRoles: [DB.readWriteRole], secret: readWrite.secret},
				]
			}
		}

		// ate-system denies ingress to every pod unless a policy admits it: the database takes its operator, its
		// own instances replicating, and the API server.
		network: {
			name: "\(Name)-network"
			type: "k8s-objects"
			properties: objects: [{
				apiVersion: "networking.k8s.io/v1"
				kind:       "NetworkPolicy"
				metadata: {name: Name, namespace: _namespace}
				spec: {
					podSelector: matchLabels: "cnpg.io/cluster": Name
					policyTypes: ["Ingress"]
					ingress: [{
						from: [
							{podSelector: matchLabels: "cnpg.io/cluster": Name},
							{podSelector: matchLabels: app: "ate-api-server"},
							{namespaceSelector: {}, podSelector: matchLabels: "app.kubernetes.io/name": "cloudnative-pg"},
						]
					}]
				}
			}]
		}

		components: [network, cluster]
		// Atespaces, actors and policies live in it: disabling the addon leaves it, as it leaves ate-system, and
		// enabling it again takes it back.
		kept: {componentNames: [cluster.name], resourceTypes: ["Cluster"]}

		policies: [{
			// The cluster component renders into its Application's namespace, so this step's topology puts it in
			// ate-system.
			name: "deploy-agent-substrate-database"
			type: "topology"
			properties: {
				clusters: [if parameter.clusters != _|_ {parameter.clusters}, ["local"]][0]
				namespace: _namespace
			}
		}, {
			name: "agent-substrate-database"
			type: "override"
			properties: selector: [network.name, cluster.name]
		}]
	}
}
