import (
	"list"
	"vela/kube"
)

connection: {
	type:        "source"
	alias:       "MongoDB Connection"
	description: "How to reach a MongoDB replica set another Application made: its hosts, version, whether it is running, and the names of its users' connection Secrets. Reads no passwords or connection strings: an app reads those from the Secrets."
}

template: {
	schema: {
		name:      string
		namespace: string
		service:   string
		hosts: [...string]
		version: string
		ready:   bool
		secrets: [string]: string
	}

	// A replica set's members change only when it is resized; a failed read keeps serving the last good list.
	storage: {
		storageTTL:     "5m"
		onStaleFailure: "use-stale"
	}

	parameter: {
		// +usage=The replica set's name: the replica-set component that made it
		// +ui:label=Replica Set
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The replica set's namespace. Default: the Application's. Under authentication, the Application's user must be able to read MongoDBCommunity objects there
		// +ui:label=Namespace
		namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}

	_ns: *parameter.namespace | context.namespace
	_rs: kube.#Get & {
		$params: resource: {
			apiVersion: "mongodbcommunity.mongodb.com/v1"
			kind:       "MongoDBCommunity"
			metadata: {name: parameter.name, namespace: _ns}
		}
	}
	_spec: *_rs.$returns.spec | {}
	_s: *_rs.$returns.status | {}
	_svc: "\(parameter.name)-svc.\(_ns).svc.cluster.local"

	output: {
		name:      parameter.name
		namespace: _ns
		service:   _svc
		// The operator's StatefulSet pods, one per member, behind its headless Service.
		hosts: [for i in list.Range(0, *_spec.members | 0, 1) {"\(parameter.name)-\(i).\(_svc):27017"}]
		version: *_s.version | *_spec.version | ""
		ready:   (*_s.phase | "") == "Running"
		// The operator writes each user's connection string into <replica set>-<user db>-<user>.
		secrets: {for u in *_spec.users | [] {(u.name): "\(parameter.name)-\(u.db)-\(u.name)"}}
	}
}
