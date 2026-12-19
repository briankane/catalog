import "vela/test"

_q: {
	definition: "rabbitmq-operator/v1alpha1/queue"
	context: {name: "orders-created", appName: "orders-messaging", namespace: "orders", appNamespace: "orders"}
	parameter: cluster: {name: "events", namespace: "rabbitmq"}
}

"renders a durable quorum queue in /, retained on the broker when the component goes": test.#ComponentRender & _q & {
	expect: output: {
		kind: "Queue"
		metadata: name: "orders-created"
		spec: {
			name:  "orders-created"
			vhost: "/"
			rabbitmqClusterReference: {name: "events", namespace: "rabbitmq"} @exact()
			type:           "quorum"
			durable:        true
			deletionPolicy: "retain"
		} @exact()
	}
}

"a classic queue need not be durable": test.#ComponentRender & _q & {
	parameter: {type: "classic", durable: false}
	expect: output: spec: {type: "classic", durable: false}
}

"a stream": test.#ComponentRender & _q & {
	parameter: type: "stream"
	expect: output: spec: type: "stream"
}

"refuses a quorum queue that isn't durable": test.#ComponentRender & _q & {
	parameter: durable: false
	expect: error: =~"a quorum queue is always durable"
}

"refuses x-queue-type in arguments, which type sets": test.#ComponentRender & _q & {
	parameter: arguments: "x-queue-type": "classic"
	expect: error: =~"arguments sets x-queue-type: set type instead"
}

"arguments, vhost, name and deletionPolicy delete": test.#ComponentRender & _q & {
	parameter: {arguments: "x-max-length": 10000, vhost: "orders", name: "created", deletionPolicy: "delete"}
	expect: output: spec: {arguments: {"x-max-length": 10000} @exact(), vhost: "orders", name: "created", deletionPolicy: "delete"}
}

"healthy once Ready, with the queue and vhost in its details": test.#ComponentStatus & _q & {
	observed: output: {metadata: generation: 1, status: {observedGeneration: 1, conditions: [{type: "Ready", status: "True"}]}}
	expect: {healthy: true, message: "Queue ready", details: {queue: "orders-created", vhost: "/"}}
}
