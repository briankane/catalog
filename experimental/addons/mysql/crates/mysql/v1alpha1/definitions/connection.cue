import "vela/kube"

connection: {
	type:        "source"
	alias:       "MySQL Connection"
	description: "How to reach a MySQL cluster another component or Application runs: the host, the port for writes and the one for reads, the name of each user's Secret, the Secret holding its CA certificate, its version and whether it is ready. Reads no password: an app reads its own from its user's Secret."
}

template: {
	schema: {
		name:      string
		namespace: string
		host:      string
		port:      int
		readPort:  int
		secrets: [string]: string
		caSecret: string
		version:  string
		ready:    bool
	}

	// A cluster's host and Secrets seldom change, and readiness is read again within the minute; a failed read keeps
	// serving the last good answer.
	storage: {
		storageTTL:     "1m"
		onStaleFailure: "use-stale"
	}

	parameter: {
		// +usage=The MySQL cluster: the cluster component that made it
		// +ui:label=Cluster
		name: =~"^[a-z]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Its namespace. Default: the Application's
		// +ui:label=Namespace
		namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}

	_ns: *parameter.namespace | context.namespace
	_get: kube.#Get & {
		// Sources read the hub: the controller's source reads don't route to other clusters.
		$params: resource: {
			apiVersion: "ps.percona.com/v1"
			kind:       "PerconaServerMySQL"
			metadata: {name: parameter.name, namespace: _ns}
		}
	}
	_spec: *_get.$returns.spec | {}
	_s: *_get.$returns.status | {}

	output: {
		name:      parameter.name
		namespace: _ns
		host:      "\(parameter.name)-haproxy.\(_ns).svc"
		port:      3306
		// The proxies serve reads apart only where there is a standby to send them to.
		readPort: [if (*_spec.mysql.size | 1) > 1 {3307}, 3306][0]
		secrets: {for u in *_spec.users | [] {(u.name): u.passwordSecretRef.name}}
		caSecret: *_spec.sslSecretName | "\(parameter.name)-ssl"
		version:  *_s.mysql.version | ""
		ready:    (*_s.state | "") == "ready"
	}
}
