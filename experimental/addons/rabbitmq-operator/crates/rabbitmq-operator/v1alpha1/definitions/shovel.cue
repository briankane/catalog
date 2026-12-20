shovel: {
	type:        "component"
	alias:       "RabbitMQ Shovel"
	description: "A shovel on a RabbitMQ cluster, moving messages from a queue or exchange on one broker to another, such as from an old cluster to its replacement. Both brokers' AMQP URIs come from one Secret you made, so no password passes through the Application. The cluster needs the rabbitmq_shovel plugin."
	attributes: {
		workload: {
			definition: {apiVersion: "rabbitmq.com/v1beta1", kind: "Shovel"}
			type: "shovels.rabbitmq.com"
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
				$from: [if $o.spec.srcQueue != _|_ {"queue \($o.spec.srcQueue)"}, "exchange \(*$o.spec.srcExchange | "")"][0]
				$to: [if $o.spec.destQueue != _|_ {"queue \($o.spec.destQueue)"}, "exchange \(*$o.spec.destExchange | "")"][0]
				message: [
					if $seen < $gen {"Waiting for the topology operator to take up the spec"},
					if (*$r.status | "") == "False" {"The topology operator can't apply it: \([if $r.message != _|_ {$r.message}, if $r.reason != _|_ {$r.reason}, "no reason given"][0])"},
					if (*$r.status | "") != "True" {"Waiting for the topology operator"},
					"Shovelling from \($from) to \($to)",
				][0]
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
		kind:       "Shovel"
		metadata: name: context.name
		spec: {
			name:                     *parameter.name | context.name
			vhost:                    parameter.vhost
			rabbitmqClusterReference: Ref
			uriSecret: name: parameter.uriSecret
			if parameter.source.queue != _|_ {srcQueue: parameter.source.queue}
			if parameter.source.exchange != _|_ {srcExchange: parameter.source.exchange}
			if parameter.source.routingKey != _|_ {srcExchangeKey: parameter.source.routingKey}
			if parameter.destination.queue != _|_ {destQueue: parameter.destination.queue}
			if parameter.destination.exchange != _|_ {destExchange: parameter.destination.exchange}
			if parameter.destination.routingKey != _|_ {destExchangeKey: parameter.destination.routingKey}
			ackMode:        parameter.ackMode
			deletionPolicy: parameter.deletionPolicy
		}
	}

	errs: [
		if (parameter.source.queue == _|_) == (parameter.source.exchange == _|_) {"source takes a queue or an exchange, one of them"},
		if (parameter.destination.queue == _|_) == (parameter.destination.exchange == _|_) {"destination takes a queue or an exchange, one of them"},
		if parameter.source.routingKey != _|_ if parameter.source.exchange == _|_ {"source.routingKey needs source.exchange: it binds the shovel's queue to that exchange"},
		if parameter.destination.routingKey != _|_ if parameter.destination.exchange == _|_ {"destination.routingKey needs destination.exchange"},
	]

	parameter: {
		// +usage=The RabbitMQ cluster that runs the shovel: its cluster component. One in another namespace must list this one in its shareWith
		// +ui:label=Cluster
		cluster: {
			// +usage=The cluster component's name
			// +ui:label=Name
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=Its namespace. Default: the Application's
			// +ui:label=Namespace
			namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		}
		// +usage=The vhost the shovel runs in. Default: /
		// +ui:label=Vhost
		vhost: *"/" | string & !=""
		// +usage=The shovel's name on the broker. Default: the component's
		// +ui:label=Shovel Name
		name?: string & !=""
		// +usage=Name of a Secret in the Application's namespace holding srcUri and destUri, each one or more AMQP URIs such as amqp://user:password@old-broker.rabbitmq.svc, separated by commas, labelled rabbitmq.com/topology-operator=true
		// +ui:label=URI Secret
		// +ui:type=SecretSelect
		uriSecret: string & !=""
		// +usage=Where messages come from on srcUri's broker: a queue, or an exchange the shovel binds a queue of its own to
		// +ui:label=Source
		source: {
			// +usage=The queue to move messages from
			// +ui:label=Queue
			queue?: string & !=""
			// +usage=The exchange to take messages from
			// +ui:label=Exchange
			exchange?: string & !=""
			// +usage=With an exchange, the routing key to bind with
			// +ui:label=Routing Key
			routingKey?: string
		}
		// +usage=Where messages go on destUri's broker: a queue, or an exchange
		// +ui:label=Destination
		destination: {
			// +usage=The queue to move messages to
			// +ui:label=Queue
			queue?: string & !=""
			// +usage=The exchange to publish them to
			// +ui:label=Exchange
			exchange?: string & !=""
			// +usage=With an exchange, the routing key to publish with. Default: each message's own
			// +ui:label=Routing Key
			routingKey?: string
		}
		// +usage=on-confirm acknowledges a message at the source only once the destination has confirmed it, so none is lost; on-publish once it is sent; no-ack never. Default: on-confirm
		// +ui:label=Ack Mode
		ackMode: *"on-confirm" | "on-publish" | "no-ack"
		// +usage=What deleting the component does on the broker: delete stops the shovel; retain leaves it running there. Default: delete
		// +ui:advanced
		// +ui:label=Deletion Policy
		deletionPolicy: *"delete" | "retain"
	}
}
