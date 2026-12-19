import "vela/test"

_conn: {
	definition: "rabbitmq-operator/v1alpha1/connection"
	crds: ["crds/rabbitmq.yaml"]
	context: {name: "broker", namespace: "orders"}
}

_rc: {
	_ns:   *"rabbitmq" | string
	_tls:  *false | bool
	_only: *false | bool
	_ready: *"True" | string
	out: {
		apiVersion: "rabbitmq.com/v1beta1"
		kind:       "RabbitmqCluster"
		metadata: {name: "events", namespace: _ns}
		spec: {
			image: "rabbitmq:4.4.2-management"
			if _tls {tls: {secretName: "events-tls", caSecretName: "events-tls", if _only {disableNonTLSListeners: true}}}
		}
		status: conditions: [
			{type: "AllReplicasReady", status: _ready},
			{type: "ClusterAvailable", status: "True"},
		]
	}
}

"how to reach a cluster, and the name of its default user's Secret": test.#SourceExec & _conn & {
	parameter: {name: "events", namespace: "rabbitmq"}
	resources: [_rc.out]
	expect: {
		output: {
			name: "events", namespace: "rabbitmq", host: "events.rabbitmq.svc", amqpPort: 5672, managementPort: 15672
			tls: false, caSecret: "", version: "4.4.2", ready: true, adminSecret: "events-default-user"
		} @exact()
		storage: {ttl: "1m", onStaleFailure: "use-stale"}
	}
}

"a TLS-only cluster gives the TLS ports and its CA Secret": test.#SourceExec & _conn & {
	parameter: {name: "events", namespace: "rabbitmq"}
	resources: [(_rc & {_tls: true, _only: true}).out]
	expect: output: {amqpPort: 5671, managementPort: 15671, tls: true, caSecret: "events-tls"}
}

"not ready while a replica isn't": test.#SourceExec & _conn & {
	parameter: {name: "events", namespace: "rabbitmq"}
	resources: [(_rc & {_ready: "False"}).out]
	expect: output: ready: false
}

"defaults to the reader's namespace": test.#SourceExec & _conn & {
	parameter: name: "events"
	resources: [(_rc & {_ns: "orders"}).out]
	expect: output: {namespace: "orders", host: "events.orders.svc"}
}
