pooler: {
	type:        "trait"
	alias:       "PgBouncer Pooler"
	description: "PgBouncer in front of a Postgres cluster, so many short-lived connections share a few to Postgres: a Pooler, reached at its own Service, named for the cluster with -pooler-rw or -pooler-ro after it."
	attributes: {
		appliesToWorkloads: ["clusters.postgresql.cnpg.io"]
		podDisruptive: false
		status: {
			healthPolicy: #"""
				isHealth: (*context.outputs.pooler.status.phase | "") == "active" && context.outputs.pooler.status.error == _|_
				"""#
			customStatus: #"""
				_s: *context.outputs.pooler.status | {}
				_spec: context.outputs.pooler.spec
				_n: _spec.instances
				_host: "\(context.outputs.pooler.metadata.name).\(context.outputs.pooler.metadata.namespace).svc"
				message: [
					if _s.error != _|_ {"Pooler refused: \(_s.error)"},
					if _s.phase != _|_ if _s.phase == "active" {"PgBouncer in \(_spec.pgbouncer.poolMode) mode, \(_n) instance\([if _n != 1 {"s"}, ""][0]), at \(_host)"},
					if _s.phase != _|_ if _s.phaseReason != _|_ {"Pooler \(_s.phase): \(_s.phaseReason)"},
					if _s.phase != _|_ {"Pooler \(_s.phase)"},
					"Waiting for CloudNativePG to start the pooler",
				][0]
				"""#
			details: #"""
				host: "\(context.outputs.pooler.metadata.name).\(context.outputs.pooler.metadata.namespace).svc"
				"""#
		}
	}
}

template: {
	let Name = "\(context.name)-pooler-\(parameter.type)"

	outputs: pooler: {
		apiVersion: "postgresql.cnpg.io/v1"
		kind:       "Pooler"
		metadata: {
			name:      Name
			namespace: context.namespace
		}
		spec: {
			cluster: name: context.name
			instances: parameter.instances
			type:      parameter.type
			pgbouncer: {
				poolMode: parameter.poolMode
				if parameter.parameters != _|_ {parameters: parameter.parameters}

				// The addon's catalog carries the PgBouncer image, so it moves with the addon rather than the operator.
				imageCatalogRef: {apiGroup: "postgresql.cnpg.io", kind: "ClusterImageCatalog", name: "cloudnative-pg", key: "pgbouncer"}
			}
		}
	}

	if parameter.monitoring {
		outputs: "pooler-monitor": {
			apiVersion: "monitoring.coreos.com/v1"
			kind:       "PodMonitor"
			metadata: {
				name:      Name
				namespace: context.namespace
			}
			spec: {
				selector: matchLabels: "cnpg.io/poolerName": Name
				podMetricsEndpoints: [{port: "metrics"}]
			}
		}
	}

	parameter: {
		// +usage=Which instances it pools for: rw, the primary, for reads and writes, or ro, the replicas, for reads alone. Default: rw
		// +ui:label=Type
		// +ui:optionLabel=rw:Primary (read-write)
		// +ui:optionLabel=ro:Replicas (read-only)
		type: *"rw" | "ro"
		// +usage=PgBouncer pods. Two or more keep connections flowing while one restarts
		// +ui:label=Instances
		instances: *1 | int & >=1
		// +usage=session gives a client one server connection for its whole session; transaction only for each transaction, which shares far more but breaks session state such as SET and prepared statements in some drivers. Default: session
		// +ui:label=Pool Mode
		// +ui:optionLabel=session:Session
		// +ui:optionLabel=transaction:Transaction
		poolMode: *"session" | "transaction"
		// +usage=PgBouncer settings, by name, such as max_client_conn or default_pool_size
		// +ui:advanced
		// +ui:label=PgBouncer Parameters
		parameters?: [string]: string
		// +usage=A PodMonitor for PgBouncer's metrics. Needs the prometheus addon, whose Prometheus picks up every PodMonitor
		// +ui:label=Monitoring
		// +ui:requiresAddon=prometheus
		monitoring: *false | bool
	}
}
