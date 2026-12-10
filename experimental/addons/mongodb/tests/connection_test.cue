import "vela/test"

_connection: {
	definition: "mongodb/v1alpha1/connection"
	context: {name: "orders-api", namespace: "team-a"}
	crds: ["crds/mongodbcommunity.yaml"]
}

_rs: {
	_name: string
	_ns:   string
	apiVersion: "mongodbcommunity.mongodb.com/v1"
	kind:       "MongoDBCommunity"
	metadata: {name: _name, namespace: _ns}
	spec: {
		type:    "ReplicaSet"
		members: 3
		version: "8.0.4"
		users: [{name: "app", db: "admin"}, {name: "reports", db: "admin"}]
	}
	status: {phase: "Running", version: "8.0.4", mongoUri: "mongodb://\(_name)-0.\(_name)-svc.\(_ns).svc.cluster.local:27017"}
}

"a replica set in another namespace: its hosts, version, readiness and Secret names": test.#SourceExec & _connection & {
	parameter: {name: "orders", namespace: "data"}
	resources: [_rs & {_name: "orders", _ns: "data"}]
	expect: {
		output: {
			name:      "orders"
			namespace: "data"
			service:   "orders-svc.data.svc.cluster.local"
			hosts: [
				"orders-0.orders-svc.data.svc.cluster.local:27017",
				"orders-1.orders-svc.data.svc.cluster.local:27017",
				"orders-2.orders-svc.data.svc.cluster.local:27017",
			]
			version: "8.0.4"
			ready:   true
			secrets: {app: "orders-admin-app", reports: "orders-admin-reports"} @exact()
		} @exact()
		calls: "vela/kube": "#Get": [{$params: resource: {kind: "MongoDBCommunity", metadata: {name: "orders", namespace: "data"}}}]
	}
}

"a replica set in the Application's namespace by default": test.#SourceExec & _connection & {
	parameter: name: "orders"
	resources: [_rs & {_name: "orders", _ns: "team-a"}]
	expect: output: {namespace: "team-a", service: "orders-svc.team-a.svc.cluster.local"}
}

"a replica set still starting: not ready, its version from the spec": test.#SourceExec & _connection & {
	parameter: {name: "orders", namespace: "data"}
	resources: [{
		apiVersion: "mongodbcommunity.mongodb.com/v1"
		kind:       "MongoDBCommunity"
		metadata: {name: "orders", namespace: "data"}
		spec: {type: "ReplicaSet", members: 1, version: "8.0.4", users: []}
		status: phase: "Pending"
	}]
	expect: output: {hosts: ["orders-0.orders-svc.data.svc.cluster.local:27017"], version: "8.0.4", ready: false, secrets: {} @exact()}
}

"a replica set that isn't there is an error": test.#SourceExec & _connection & {
	parameter: {name: "nope", namespace: "data"}
	resources: []
	expect: error: =~"nope"
}
