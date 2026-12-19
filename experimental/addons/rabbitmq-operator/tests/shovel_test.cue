import "vela/test"

_s: {
	definition: "rabbitmq-operator/v1alpha1/shovel"
	context: {name: "move-orders", appName: "move", namespace: "rabbitmq", appNamespace: "rabbitmq"}
	parameter: {cluster: name: "events-44", uriSecret: "move-orders-uris"}
}
_sq: _s & {parameter: {source: queue: "orders", destination: queue: "orders"}}

"renders a shovel from a queue to a queue, both URIs from one Secret by name, acknowledged on confirm": test.#ComponentRender & _sq & {
	expect: output: {
		kind: "Shovel"
		metadata: name: "move-orders"
		spec: {
			name:                     "move-orders"
			vhost:                    "/"
			rabbitmqClusterReference: {name: "events-44"} @exact()
			uriSecret: {name: "move-orders-uris"} @exact()
			srcQueue:       "orders"
			destQueue:      "orders"
			ackMode:        "on-confirm"
			deletionPolicy: "delete"
		} @exact()
	}
}

"from an exchange with a routing key, to an exchange": test.#ComponentRender & _s & {
	parameter: {source: {exchange: "orders", routingKey: "order.*"}, destination: {exchange: "orders", routingKey: "order.moved"}}
	expect: output: spec: {srcExchange: "orders", srcExchangeKey: "order.*", destExchange: "orders", destExchangeKey: "order.moved", srcQueue?: _|_, destQueue?: _|_}
}

"refuses a source with both a queue and an exchange": test.#ComponentRender & _sq & {
	parameter: source: exchange: "orders"
	expect: error: =~"source takes a queue or an exchange, one of them"
}

"refuses a destination with neither": test.#ComponentRender & _s & {
	parameter: source: queue: "orders"
	expect: error: =~"destination takes a queue or an exchange, one of them"
}

"refuses a source routing key without an exchange": test.#ComponentRender & _sq & {
	parameter: source: routingKey: "x"
	expect: error: =~"source.routingKey needs source.exchange"
}

"healthy once Ready, saying what it moves": test.#ComponentStatus & _sq & {
	observed: output: {metadata: generation: 1, status: {observedGeneration: 1, conditions: [{type: "Ready", status: "True"}]}}
	expect: {healthy: true, message: "Shovelling from queue orders to queue orders"}
}
