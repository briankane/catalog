exchange: {
	type:        "component"
	alias:       "RabbitMQ Exchange"
	description: "An exchange on a RabbitMQ cluster, which routes messages to the queues bound to it."
	attributes: {
		workload: {
			definition: {apiVersion: "rabbitmq.com/v1beta1", kind: "Exchange"}
			type: "exchanges.rabbitmq.com"
		}
		status: {
			healthPolicy: #"""
				$o: *context.output | {}
				$s: *$o.status | {}
				$gen: *$o.metadata.generation | 0
				$seen: *$s.observedGeneration | 0
				isHealth: $seen >= $gen && len([for c in *$s.conditions | [] if c.type == "Ready" if c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				$o: *context.output | {}
				$s: *$o.status | {}
				$gen: *$o.metadata.generation | 0
				$seen: *$s.observedGeneration | 0
				$r: [for c in *$s.conditions | [] if c.type == "Ready" {c}, {}][0]
				message: [
					if $seen < $gen {"Waiting for the topology operator to take up the spec"},
					if (*$r.status | "") == "False" {"The topology operator can't apply it: \([if $r.message != _|_ {$r.message}, if $r.reason != _|_ {$r.reason}, "no reason given"][0])"},
					if (*$r.status | "") != "True" {"Waiting for the topology operator"},
					"Exchange ready",
				][0]
				"""#
			details: #"""
				exchange: *context.output.spec.name | ""
				vhost: *context.output.spec.vhost | "/"
				"""#
		}
	}
}

template: {
	let Ref = {
		name: parameter.cluster.name
		if parameter.cluster.namespace != _|_ {namespace: parameter.cluster.namespace}
	}
	output: {
		apiVersion: "rabbitmq.com/v1beta1"
		kind:       "Exchange"
		metadata: name: context.name
		spec: {
			name:                     *parameter.name | context.name
			vhost:                    parameter.vhost
			rabbitmqClusterReference: Ref
			type:                     parameter.type
			durable:                  parameter.durable
		}
	}

	parameter: {
		// +usage=The RabbitMQ cluster: its cluster component. One in another namespace must list this one in its shareWith
		// +ui:label=Cluster
		cluster: {
			// +usage=The cluster component's name
			// +ui:label=Name
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=Its namespace. Default: the Application's
			// +ui:label=Namespace
			namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		}
		// +usage=The vhost the exchange lives in. Default: /
		// +ui:label=Vhost
		vhost: *"/" | string & !=""
		// +usage=The exchange's name on the broker. Default: the component's
		// +ui:label=Exchange Name
		name?: string & !=""
		// +usage=topic routes by pattern, direct by exact routing key, fanout to every bound queue, headers by message headers. Default: topic
		// +ui:label=Type
		type: *"topic" | "direct" | "fanout" | "headers"
		// +usage=Keep the exchange across a broker restart. Default: on
		// +ui:label=Durable
		durable: *true | bool
	}
}
