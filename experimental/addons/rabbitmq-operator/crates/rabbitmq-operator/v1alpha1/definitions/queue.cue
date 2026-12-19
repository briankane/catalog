queue: {
	type:        "component"
	alias:       "RabbitMQ Queue"
	description: "A queue on a RabbitMQ cluster: quorum by default, or classic or a stream. Deleting the component leaves the queue and its messages on the broker, unless deletionPolicy is delete. Bind it to exchanges with the binding trait."
	attributes: {
		workload: {
			definition: {apiVersion: "rabbitmq.com/v1beta1", kind: "Queue"}
			type: "queues.rabbitmq.com"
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
					"Queue ready",
				][0]
				"""#
			details: #"""
				queue: *context.output.spec.name | ""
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
		kind:       "Queue"
		metadata: name: context.name
		spec: {
			name:                     *parameter.name | context.name
			vhost:                    parameter.vhost
			rabbitmqClusterReference: Ref
			type:                     parameter.type
			durable:                  parameter.durable
			if parameter.arguments != _|_ {arguments: parameter.arguments}
			deletionPolicy: parameter.deletionPolicy
		}
	}

	errs: [
		if !parameter.durable if parameter.type != "classic" {"a \(parameter.type) queue is always durable: set durable, or use a classic queue"},
		if parameter.arguments != _|_ if parameter.arguments["x-queue-type"] != _|_ {"arguments sets x-queue-type: set type instead"},
	]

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
		// +usage=The vhost the queue lives in. Default: /
		// +ui:label=Vhost
		vhost: *"/" | string & !=""
		// +usage=The queue's name on the broker. Default: the component's
		// +ui:label=Queue Name
		name?: string & !=""
		// +usage=quorum is replicated across nodes and survives losing one; classic sits on one node; stream is an append-only log consumers replay. Default: quorum
		// +ui:label=Type
		type: *"quorum" | "classic" | "stream"
		// +usage=Keep the queue across a broker restart. Quorum queues and streams always are. Default: on
		// +ui:label=Durable
		durable: *true | bool
		// +usage=Queue arguments, such as x-max-length or x-message-ttl
		// +ui:advanced
		// +ui:label=Arguments
		arguments?: {...}
		// +usage=What deleting the component does on the broker: retain keeps the queue and its messages; delete drops the queue and every message in it. Default: retain
		// +ui:label=Deletion Policy
		deletionPolicy: *"retain" | "delete"
	}
}
