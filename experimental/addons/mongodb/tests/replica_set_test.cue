import "vela/test"

_rs: {
	definition: "../crates/mongodb/v1alpha1/definitions/replica-set"
	context: {name: "orders", namespace: "shop"}
	parameter: users: app: {database: "orders", passwordSecret: name: "orders-app"}
}

"a one-member replica set with a user owning its database, the password read from a Secret": test.#ComponentRender & _rs & {
	expect: {
		output: {
			apiVersion: "mongodbcommunity.mongodb.com/v1"
			kind:       "MongoDBCommunity"
			metadata: name: "orders"
			spec: {
				type:    "ReplicaSet"
				members: 1
				version: "8.0.40"
				security: authentication: modes: ["SCRAM"]
				users: [{
					name: "app"
					db:   "admin"
					passwordSecretRef: {name: "orders-app", key: "password"}
					roles: [{name: "dbOwner", db: "orders"}]
					scramCredentialsSecretName: "orders-app"
				}]
				statefulSet: spec: {
					template: spec: {
						serviceAccountName: "orders-mongodb"
						containers: [{name: "mongod", resources: {requests: {cpu: "500m", memory: "1Gi"}, limits: memory: "1Gi"}}]
					}
					volumeClaimTemplates: [{metadata: name: "data-volume", spec: resources: requests: storage: "10Gi"}]
				}
			}
		}
		outputs: {
			"service-account": {kind: "ServiceAccount", metadata: name: "orders-mongodb"}
			role: {
				kind: "Role"
				metadata: name: "orders-mongodb"
				rules: [{resources: ["secrets"], verbs: ["get"]}, {resources: ["pods"], verbs: ["patch", "delete", "get"]}]
			}
			"role-binding": {
				kind: "RoleBinding"
				roleRef: name: "orders-mongodb"
				subjects: [{kind: "ServiceAccount", name: "orders-mongodb", namespace: "shop"}]
			}
		}
	}
}

"members, a version, a storage class, and roles of the user's own": test.#ComponentRender & _rs & {
	parameter: {
		members: 3
		version: "7.0.50"
		storage: {size: "50Gi", class: "fast"}
		users: app: roles: [{name: "read", db: "orders"}]
	}
	expect: output: spec: {
		members: 3
		version: "7.0.50"
		users: [{roles: [{name: "read", db: "orders"}] @exact()}]
		statefulSet: spec: volumeClaimTemplates: [{spec: {storageClassName: "fast", resources: requests: storage: "50Gi"}}]
	}
}

"refuses an even number of members, which can't keep a majority any better than one fewer": test.#ComponentRender & _rs & {
	parameter: members: 2
	expect: error: =~"members"
}

"ready once the operator reports the replica set Running": test.#ComponentStatus & _rs & {
	observed: output: status: {phase: "Running", version: "8.0.40", mongoUri: "mongodb://orders-0.orders-svc.shop.svc.cluster.local:27017/?replicaSet=orders"}
	expect: {
		healthy: true
		message: "Running"
		details: {
			uri:     "mongodb://orders-0.orders-svc.shop.svc.cluster.local:27017/?replicaSet=orders"
			version: "8.0.40"
			// The operator writes each user's connection strings into a Secret of its own.
			connectionSecrets: "orders-admin-app"
		}
	}
}

"not ready while pending, saying why": test.#ComponentStatus & _rs & {
	observed: output: status: {phase: "Pending", message: "ReplicaSet is not yet ready, retrying in 10 seconds"}
	expect: {healthy: false, message: "ReplicaSet is not yet ready, retrying in 10 seconds"}
}

"not ready before the operator has looked at it": test.#ComponentStatus & _rs & {
	expect: {healthy: false, message: "Waiting for the MongoDB operator"}
}
