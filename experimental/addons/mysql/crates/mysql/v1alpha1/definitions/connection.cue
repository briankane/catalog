import "vela/kube"

connection: {
	type:        "source"
	alias:       "MySQL Connection"
	description: "How to reach a MySQL cluster another component or Application runs: the host, the port for writes and the one for reads, a user with its database and the name of its Secret, the Secret holding its CA certificate, its version and whether it is ready. Reads no password: an app reads its own from its user's Secret."
}

template: {
	schema: {
		name:      string
		namespace: string
		host:      string
		port:      int
		readPort:  int
		user:      string
		database:  string
		secret:    string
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
		// +usage=The user to sign in as, whose Secret and database it gives. Default: the first in the cluster's users
		// +ui:label=User
		user?: =~"^[A-Za-z][A-Za-z0-9_]{0,31}$"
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
	_users: *_spec.users | []
	_wanted: [for u in _users if parameter.user == _|_ {u}, for u in _users if parameter.user != _|_ if u.name == parameter.user {u}]
	_user: [if len(_wanted) > 0 {_wanted[0]}, {}][0]

	// A user the cluster doesn't have fails the source, naming it, rather than handing an app an empty Secret name.
	if _get.$returns != _|_ if parameter.user != _|_ if len(_wanted) == 0 {
		output: secret: "\(parameter.name) has no user \(parameter.user)" & ""
	}

	output: {
		name:      parameter.name
		namespace: _ns
		host:      "\(parameter.name)-haproxy.\(_ns).svc"
		port:      3306
		// The proxies serve reads apart only where there is a standby to send them to.
		readPort: [if (*_spec.mysql.size | 1) > 1 {3307}, 3306][0]
		user:     *_user.name | ""
		database: *_user.dbs[0] | ""
		secret:   *_user.passwordSecretRef.name | ""
		secrets: {for u in _users {(u.name): u.passwordSecretRef.name}}
		caSecret: *_spec.sslSecretName | "\(parameter.name)-ssl"
		version:  *_s.mysql.version | ""
		ready:    (*_s.state | "") == "ready"
	}
}
