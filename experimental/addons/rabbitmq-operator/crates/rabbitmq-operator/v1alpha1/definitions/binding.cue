binding: {
	type:        "trait"
	alias:       "RabbitMQ Bindings"
	description: "Binds a queue component to exchanges, each with a routing key, on the queue's cluster and vhost."
	attributes: {
		appliesToWorkloads: ["queues.rabbitmq.com"]
		podDisruptive: false
		status: customStatus: #"""
			$n: len(*context.outputs | {})
			message: "\($n) binding(s)"
			"""#
	}
}

template: {
	let Q = context.output.spec

	outputs: {
		for i, b in parameter.bindings {
			"binding-\(i)": {
				apiVersion: "rabbitmq.com/v1beta1"
				kind:       "Binding"
				metadata: name: "\(context.name)-\(b.exchange)-\(i)"
				spec: {
					vhost:                    *Q.vhost | "/"
					rabbitmqClusterReference: Q.rabbitmqClusterReference
					source:                   b.exchange
					destination:              Q.name
					destinationType:          "queue"
					if b.routingKey != _|_ {routingKey: b.routingKey}
					if b.arguments != _|_ {arguments: b.arguments}
				}
			}
		}
	}

	parameter: {
		// +usage=The exchanges to bind the queue to
		// +ui:label=Bindings
		// +ui:rowKey=exchange
		// +ui:itemLabel=exchange
		bindings: [...{
			// +usage=The exchange's name on the broker, in the queue's vhost
			// +ui:label=Exchange
			exchange: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			// +usage=The routing key, or pattern on a topic exchange, such as order.created or order.*
			// +ui:label=Routing Key
			routingKey?: string
			// +usage=Binding arguments, such as the headers a headers exchange matches
			// +ui:advanced
			// +ui:label=Arguments
			arguments?: {...}
		}] & [_, ...]
	}
}
