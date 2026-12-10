"replica-set": {
	type:        "component"
	description: "A MongoDB replica set of the Application's own, on MongoDB's operator, with users whose passwords are read from Secrets in the Application's namespace."
	attributes: {
		workload: type: "autodetects.core.oam.dev"
		status: {
			healthPolicy: #"""
				isHealth: *(context.output.status.phase == "Running") | false
				"""#
			customStatus: #"""
				message: [
					if context.output.status.message != _|_ if context.output.status.message != "" {context.output.status.message},
					if context.output.status.phase != _|_ {context.output.status.phase},
					"Waiting for the MongoDB operator",
				][0]
				"""#
			details: #"""
				import "strings"

				if context.output.status.mongoUri != _|_ {uri: context.output.status.mongoUri}
				if context.output.status.version != _|_ {version: context.output.status.version}
				connectionSecrets: strings.Join([for u in context.output.spec.users {"\(context.output.metadata.name)-\(u.db)-\(u.name)"}], ", ")
				"""#
		}
	}
}

template: {
	// Each replica set runs as a ServiceAccount of its own, with what its pods need, so the operator's chart needs no
	// roles in the Application's namespace and two replica sets there don't share one.
	let SA = "\(context.name)-mongodb"

	output: {
		apiVersion: "mongodbcommunity.mongodb.com/v1"
		kind:       "MongoDBCommunity"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			type:    "ReplicaSet"
			members: parameter.members
			version: parameter.version
			security: authentication: modes: ["SCRAM"]
			users: [for n, u in parameter.users {
				name: n
				db:   "admin"
				passwordSecretRef: {name: u.passwordSecret.name, key: u.passwordSecret.key}
				roles: [if u.roles != _|_ for r in u.roles {r}, if u.roles == _|_ {name: "dbOwner", db: u.database}]
				scramCredentialsSecretName: "\(context.name)-\(n)"
			}]
			statefulSet: spec: {
				template: spec: {
					serviceAccountName: SA
					containers: [{
						name: "mongod"
						resources: {
							requests: {cpu: parameter.cpu, memory: parameter.memory}
							limits: memory: parameter.memory
						}
					}]
				}
				volumeClaimTemplates: [{
					metadata: name: "data-volume"
					spec: {
						if parameter.storage.class != _|_ {storageClassName: parameter.storage.class}
						resources: requests: storage: parameter.storage.size
					}
				}]
			}
		}
	}

	outputs: {
		"service-account": {
			apiVersion: "v1"
			kind:       "ServiceAccount"
			metadata: {name: SA, namespace: context.namespace}
		}
		role: {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "Role"
			metadata: {name: SA, namespace: context.namespace}
			rules: [
				{apiGroups: [""], resources: ["secrets"], verbs: ["get"]},
				{apiGroups: [""], resources: ["pods"], verbs: ["patch", "delete", "get"]},
			]
		}
		"role-binding": {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "RoleBinding"
			metadata: {name: SA, namespace: context.namespace}
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: SA}
			subjects: [{kind: "ServiceAccount", name: SA, namespace: context.namespace}]
		}
	}

	parameter: {
		// +usage=The replica set's users, by name, each signing in on the admin database
		// +ui:label=Users
		users: [=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"]: {
			// +usage=The database the user owns, given dbOwner on it unless roles says otherwise
			// +ui:label=Database
			database: string
			// +usage=The Secret in the Application's namespace holding the user's password
			// +ui:label=Password Secret
			passwordSecret: {
				// +usage=The Secret's name
				// +ui:label=Name
				name: string
				// +usage=The key holding the password
				// +ui:label=Key
				key: *"password" | string
			}
			// +usage=The user's roles, in place of dbOwner on its database
			// +ui:advanced
			// +ui:label=Roles
			roles?: [...{
				// +ui:label=Role
				name: string
				// +ui:label=Database
				db: string
			}]
		}
		// +usage=MongoDB version, as the community server image tag
		// +ui:label=Version
		// +ui:placeholder=8.0.40
		version: *"8.0.40" | string
		// +usage=Members of the replica set: 1, or 3, 5 or 7 for a majority that survives losing some
		// +ui:label=Members
		members: *1 | 3 | 5 | 7
		// +usage=CPU each member asks for
		// +ui:type=CPU
		// +ui:label=CPU
		cpu: *"500m" | string
		// +usage=Memory each member asks for, and its limit
		// +ui:type=Memory
		// +ui:label=Memory
		memory: *"1Gi" | string
		// +usage=Each member's data volume
		// +ui:label=Storage
		storage: {
			// +usage=Its size
			// +ui:label=Size
			size: *"10Gi" | string
			// +usage=Its storage class. Default: the cluster's
			// +ui:label=Class
			class?: string
		}
	}
}
