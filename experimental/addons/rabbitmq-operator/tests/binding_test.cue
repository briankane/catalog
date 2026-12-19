import "vela/test"

_b: {
	definition: "rabbitmq-operator/v1alpha1/binding"
	context: {name: "orders-created", appName: "orders-messaging", namespace: "orders", appNamespace: "orders"}
	workload: {
		apiVersion: "rabbitmq.com/v1beta1"
		kind:       "Queue"
		metadata: name: "orders-created"
		spec: {name: "orders-created", vhost: "orders", rabbitmqClusterReference: {name: "events", namespace: "rabbitmq"}}
	}
}

"binds the queue to each exchange on its own cluster and vhost": test.#TraitRender & _b & {
	parameter: bindings: [{exchange: "orders", routingKey: "order.created"}, {exchange: "audit"}]
	expect: outputs: {
		"binding-0": {
			kind: "Binding"
			metadata: name: "orders-created-orders-0"
			spec: {vhost: "orders", rabbitmqClusterReference: {name: "events", namespace: "rabbitmq"}, source: "orders", destination: "orders-created", destinationType: "queue", routingKey: "order.created"} @exact()
		}
		"binding-1": {metadata: name: "orders-created-audit-1", spec: {source: "audit", routingKey?: _|_}}
	} @exact()
}

"arguments for a headers exchange": test.#TraitRender & _b & {
	parameter: bindings: [{exchange: "by-region", arguments: {"x-match": "all", region: "eu"}}]
	expect: outputs: "binding-0": spec: arguments: {"x-match": "all", region: "eu"} @exact()
}

"refuses no bindings": test.#TraitRender & _b & {
	parameter: bindings: []
	expect: error: =~"bindings"
}

"counts the bindings it rendered": test.#TraitStatus & _b & {
	parameter: bindings: [{exchange: "orders"}, {exchange: "audit"}]
	expect: message: "2 binding(s)"
}
