policy: {
	type:        "component"
	alias:       "RabbitMQ Policy"
	description: "A policy on a RabbitMQ cluster, setting arguments such as a length limit or a TTL on every queue or exchange whose name matches a pattern."
	attributes: {
		workload: {
			definition: {apiVersion: "rabbitmq.com/v1beta1", kind: "Policy"}
			type: "policies.rabbitmq.com"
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
					"Policy ready",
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
		kind:       "Policy"
		metadata: name: context.name
		spec: {
			name:                     *parameter.name | context.name
			vhost:                    parameter.vhost
			rabbitmqClusterReference: Ref
			pattern:                  parameter.pattern
			applyTo:                  parameter.applyTo
			priority:                 parameter.priority
			definition:               parameter.definition
		}
	}

	errs: [
		for k, _ in parameter.definition if k =~ "^ha-" {"definition sets \(k): RabbitMQ 4 removed classic queue mirroring, so the broker refuses ha-* keys. Use quorum queues instead"},
		if len(parameter.definition) == 0 {"definition sets nothing: give the policy's keys, such as max-length"},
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
		// +usage=The vhost the policy applies in. Default: /
		// +ui:label=Vhost
		vhost: *"/" | string & !=""
		// +usage=The policy's name on the broker. Default: the component's
		// +ui:label=Policy Name
		name?: string & !=""
		// +usage=A regular expression the names of the queues or exchanges it applies to match, such as ^orders\.
		// +ui:label=Pattern
		pattern: string & !=""
		// +usage=What it applies to. Default: queues
		// +ui:label=Apply To
		applyTo: *"queues" | "classic_queues" | "quorum_queues" | "streams" | "exchanges" | "all"
		// +usage=Which policy wins where several match the same name: the highest. Default: 0
		// +ui:label=Priority
		priority: *0 | int & >=0
		// +usage=The policy's keys, such as max-length: 10000 or message-ttl: 60000
		// +ui:label=Definition
		definition: {...}
	}
}
