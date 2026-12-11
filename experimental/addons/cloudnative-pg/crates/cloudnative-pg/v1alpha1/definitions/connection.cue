import "vela/kube"

connection: {
	type:        "source"
	alias:       "Postgres Connection"
	description: "How to reach a Postgres cluster another component or Application runs: its read-write and read-only hosts, port, app database and owner, the name of the Secret holding the owner's credentials, its major version and whether it is ready. Reads no password: an app reads that from the Secret."
}

template: {
	schema: {
		name:      string
		namespace: string
		host:      string
		readHost:  string
		port:      int
		database:  string
		owner:     string
		secret:    string
		version:   int
		ready:     bool
		primary:   string
	}

	// A cluster's hosts and Secret never change, and readiness is read again within the minute; a failed read keeps
	// serving the last good answer.
	storage: {
		storageTTL:     "1m"
		onStaleFailure: "use-stale"
	}

	parameter: {
		// +usage=The Postgres cluster: the cluster component that made it
		// +ui:label=Cluster
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Its namespace. Default: the Application's
		// +ui:label=Namespace
		namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}

	_ns: *parameter.namespace | context.namespace
	_get: kube.#Get & {
		// Sources read the hub: the controller's source reads don't route to other clusters.
		$params: {
			resource: {
				apiVersion: "postgresql.cnpg.io/v1"
				kind:       "Cluster"
				metadata: {name: parameter.name, namespace: _ns}
			}
		}
	}
	_spec: *_get.$returns.spec | {}
	_s: *_get.$returns.status | {}
	// A cluster restored from backups gets the app database and owner, unless it had them already.
	_initdb: *_spec.bootstrap.initdb | {}
	// Picked from a list: a default naming another output field (`*_initdb.owner | database`) resolves to null.
	_database: [if _initdb.database != _|_ {_initdb.database}, "app"][0]

	output: {
		name:      parameter.name
		namespace: _ns
		host:      "\(parameter.name)-rw.\(_ns).svc"
		readHost:  "\(parameter.name)-ro.\(_ns).svc"
		port:      5432
		database:  _database
		owner: [if _initdb.owner != _|_ {_initdb.owner}, _database][0]
		secret: *_initdb.secret.name | "\(parameter.name)-app"
		version: [if _s.pgDataImageInfo.majorVersion != _|_ {_s.pgDataImageInfo.majorVersion}, if _spec.imageCatalogRef.major != _|_ {_spec.imageCatalogRef.major}, 0][0]
		ready: len([for c in *_s.conditions | [] if c.type == "Ready" && c.status == "True" {c}]) > 0
		primary: *_s.currentPrimary | ""
	}
}
