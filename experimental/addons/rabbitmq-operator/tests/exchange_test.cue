import "vela/test"

_e: {
	definition: "rabbitmq-operator/v1alpha1/exchange"
	context: {name: "orders", appName: "orders-messaging", namespace: "orders", appNamespace: "orders"}
	parameter: cluster: name: "events"
}

"renders a durable topic exchange in /": test.#ComponentRender & _e & {
	expect: output: {
		kind: "Exchange"
		metadata: name: "orders"
		spec: {name: "orders", vhost: "/", rabbitmqClusterReference: {name: "events"} @exact(), type: "topic", durable: true} @exact()
	}
}

"a fanout exchange under another name": test.#ComponentRender & _e & {
	parameter: {type: "fanout", name: "orders.events", vhost: "orders"}
	expect: output: spec: {type: "fanout", name: "orders.events", vhost: "orders"}
}

"refuses a type RabbitMQ has no exchange for": test.#ComponentRender & _e & {
	parameter: type: "x-delayed-message"
	expect: error: =~"type"
}

"healthy once Ready": test.#ComponentStatus & _e & {
	observed: output: {metadata: generation: 1, status: {observedGeneration: 1, conditions: [{type: "Ready", status: "True"}]}}
	expect: {healthy: true, message: "Exchange ready", details: {exchange: "orders", vhost: "/"}}
}
