import "vela/kube"

connection: {
	type:        "source"
	alias:       "Valkey Connection"
	description: "How to reach a Valkey another component or Application runs: the host and port of its Service, whether it is standalone or a sharded cluster, the name of the Secret holding its password, whether it serves TLS and whether it is ready. Reads no password: an app reads its own from the Secret."
}

template: {
	schema: {
		name:      string
		namespace: string
		host:      string
		port:      int
		mode:      string
		secret:    string
		tls:       bool
		ready:     bool
	}

	// A cluster's host and Secret never change, and readiness is read again within the minute; a failed read keeps
	// serving the last good answer.
	storage: {
		storageTTL:     "1m"
		onStaleFailure: "use-stale"
	}

	parameter: {
		// +usage=The Valkey: the cluster component that made it
		// +ui:label=Cluster
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Its namespace. Default: the Application's
		// +ui:label=Namespace
		namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}

	_ns: *parameter.namespace | context.namespace
	_get: kube.#Get & {
		// Sources read the hub: the controller's source reads don't route to other clusters.
		$params: resource: {
			apiVersion: "hyperspike.io/v1"
			kind:       "Valkey"
			metadata: {name: parameter.name, namespace: _ns}
		}
	}
	_spec: *_get.$returns.spec | {}
	_s: *_get.$returns.status | {}
	_anon: *_spec.anonymousAuth | false
	_ready: [for c in *_s.conditions | [] if c.type == "Ready" if c.status == "True" {c}]

	output: {
		name:      parameter.name
		namespace: _ns
		host:      "\(parameter.name).\(_ns).svc"
		port:      6379
		mode: [if (*_spec.standalone | false) {"standalone"}, "cluster"][0]
		secret: [if _anon {""}, *_spec.servicePassword.name | parameter.name][0]
		tls:   *_spec.tls | false
		ready: len(_ready) > 0
	}
}
