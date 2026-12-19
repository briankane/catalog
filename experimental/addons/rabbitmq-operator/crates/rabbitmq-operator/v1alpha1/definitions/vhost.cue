vhost: {
	type:        "component"
	alias:       "RabbitMQ Vhost"
	description: "A virtual host on a RabbitMQ cluster, with quorum queues by default. Deleting the component leaves the vhost and its queues on the broker, unless deletionPolicy is delete."
	attributes: {
		workload: {
			definition: {apiVersion: "rabbitmq.com/v1beta1", kind: "Vhost"}
			type: "vhosts.rabbitmq.com"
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
					"Vhost ready",
				][0]
				"""#
			details: #"""
				vhost: *context.output.spec.name | ""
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
		kind:       "Vhost"
		metadata: name: context.name
		spec: {
			name:                     *parameter.name | context.name
			rabbitmqClusterReference: Ref
			defaultQueueType:         parameter.defaultQueueType
			deletionPolicy:           parameter.deletionPolicy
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
		// +usage=The vhost's name on the broker. Default: the component's
		// +ui:label=Vhost Name
		name?: string & !=""
		// +usage=The type a queue declared without one gets. Default: quorum, replicated and safe across a node's loss
		// +ui:label=Default Queue Type
		defaultQueueType: *"quorum" | "classic" | "stream"
		// +usage=What deleting the component does on the broker: retain keeps the vhost and every queue and message in it; delete drops them all. Default: retain
		// +ui:label=Deletion Policy
		deletionPolicy: *"retain" | "delete"
	}
}
