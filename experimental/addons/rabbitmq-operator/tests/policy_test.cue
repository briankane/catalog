import "vela/test"

_p: {
	definition: "rabbitmq-operator/v1alpha1/policy"
	context: {name: "orders", appName: "orders-messaging", namespace: "orders", appNamespace: "orders"}
	parameter: {cluster: name: "events", pattern: "^orders\\."}
}
_pd: _p & {parameter: definition: "max-length": 10000}

"renders a policy over queues matching the pattern": test.#ComponentRender & _pd & {
	expect: output: {
		kind: "Policy"
		spec: {name: "orders", vhost: "/", rabbitmqClusterReference: {name: "events"}, pattern: "^orders\\.", applyTo: "queues", priority: 0, definition: {"max-length": 10000} @exact()} @exact()
	}
}

"applyTo and priority": test.#ComponentRender & _pd & {
	parameter: {applyTo: "quorum_queues", priority: 5}
	expect: output: spec: {applyTo: "quorum_queues", priority: 5}
}

"refuses ha-* keys, which RabbitMQ 4 removed": test.#ComponentRender & _p & {
	parameter: definition: "ha-mode": "all"
	expect: error: =~"definition sets ha-mode: RabbitMQ 4 removed classic queue mirroring"
}

"refuses an empty definition": test.#ComponentRender & _p & {
	parameter: definition: {}
	expect: error: =~"definition sets nothing"
}

"refuses an applyTo RabbitMQ doesn't know": test.#ComponentRender & _pd & {
	parameter: applyTo: "topics"
	expect: error: =~"applyTo"
}
