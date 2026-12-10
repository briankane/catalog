cluster: {
	type:        "component"
	description: "A ClickHouse cluster of the Application's own, on ClickHouse's operator, with the Keeper it coordinates through. The default user's password is read from a Secret in the Application's namespace."
	attributes: {
		workload: type: "autodetects.core.oam.dev"
		status: {
			healthPolicy: #"""
				_ready: [for o in [context.output, context.outputs.keeper] {[if o.status.conditions != _|_ for c in o.status.conditions if c.type == "Ready" if c.status == "True" {c}]}]
				isHealth: len(_ready[0]) > 0 && len(_ready[1]) > 0
				"""#
			customStatus: #"""
				_cluster: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" {c}]
				_keeper: [if context.outputs.keeper.status.conditions != _|_ for c in context.outputs.keeper.status.conditions if c.type == "Ready" {c}]
				message: [
					for c in _cluster if c.status != "True" if c.message != _|_ if c.message != "" {c.message},
					for c in _cluster if c.status != "True" if c.reason != _|_ {c.reason},
					for c in _keeper if c.status != "True" if c.message != _|_ if c.message != "" {"Keeper: \(c.message)"},
					for c in _keeper if c.status != "True" if c.reason != _|_ {"Keeper: \(c.reason)"},
					for c in _cluster if c.status == "True" for k in _keeper if k.status == "True" {"Ready"},
					"Waiting for the ClickHouse operator",
				][0]
				"""#
			details: #"""
				host:   "\(context.output.metadata.name)-clickhouse-headless.\(context.output.metadata.namespace)"
				http:   "8123"
				native: "9000"
				if context.output.status.version != _|_ {version: context.output.status.version}
				"""#
		}
	}
}

template: {
	#Volume: {
		_size: string
		accessModes: ["ReadWriteOnce"]
		if parameter.storage.class != _|_ {storageClassName: parameter.storage.class}
		resources: requests: storage: _size
	}

	output: {
		apiVersion: "clickhouse.com/v1alpha1"
		kind:       "ClickHouseCluster"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			replicas: parameter.replicas
			shards:   parameter.shards
			keeperClusterRef: name: "\(context.name)-keeper"
			settings: defaultUserPassword: secret: {name: parameter.passwordSecret.name, key: parameter.passwordSecret.key}
			// The operator's keys, Keeper's identity among them, in a Secret that outlives the Application, as the
			// volumes do: a cluster made again on them must present the same identity to its Keeper.
			externalSecret: {name: [if parameter.keysSecret != _|_ {parameter.keysSecret}, parameter.passwordSecret.name][0], policy: "Manage"}
			dataVolumeClaimSpec: #Volume & {_size: parameter.storage.size}
			containerTemplate: {
				if parameter.version != _|_ {image: tag: parameter.version}
				resources: {
					requests: {cpu: parameter.cpu, memory: parameter.memory}
					limits: memory: parameter.memory
				}
			}
		}
	}

	outputs: keeper: {
		apiVersion: "clickhouse.com/v1alpha1"
		kind:       "KeeperCluster"
		metadata: {
			name:      "\(context.name)-keeper"
			namespace: context.namespace
		}
		spec: {
			replicas: parameter.keeper.replicas
			dataVolumeClaimSpec: #Volume & {_size: parameter.keeper.storage}
			if parameter.version != _|_ {containerTemplate: image: tag: parameter.version}
		}
	}

	parameter: {
		// +usage=The Secret in the Application's namespace holding the default user's password
		// +ui:label=Password Secret
		passwordSecret: {
			// +usage=The Secret's name
			// +ui:label=Name
			name: string
			// +usage=The key holding the password
			// +ui:label=Key
			key: *"password" | string
		}
		// +usage=The Secret in the Application's namespace the operator keeps the cluster's own keys in, adding any that are missing: Keeper's identity, the interserver password. Keep it with the volumes. Default: the password Secret
		// +ui:advanced
		// +ui:label=Keys Secret
		keysSecret?: string
		// +usage=ClickHouse version, as the image tag. Default: the operator's
		// +ui:label=Version
		// +ui:placeholder=25.8
		version?: string
		// +usage=Replicas of each shard
		// +ui:label=Replicas
		replicas: *1 | int & >=1
		// +usage=Shards the data is split across
		// +ui:label=Shards
		shards: *1 | int & >=1
		// +usage=CPU each replica asks for
		// +ui:type=CPU
		// +ui:label=CPU
		cpu: *"500m" | string
		// +usage=Memory each replica asks for, and its limit
		// +ui:type=Memory
		// +ui:label=Memory
		memory: *"2Gi" | string
		// +usage=Each replica's data volume
		// +ui:label=Storage
		storage: {
			// +usage=Its size
			// +ui:label=Size
			size: *"10Gi" | string
			// +usage=Its storage class. Default: the cluster's
			// +ui:label=Class
			class?: string
		}
		// +usage=The Keeper ClickHouse coordinates replicas through
		// +ui:advanced
		// +ui:label=Keeper
		keeper: {
			// +usage=Keeper replicas: 1, or 3 or 5 for a quorum that survives losing one or two
			// +ui:label=Replicas
			replicas: *1 | 3 | 5
			// +usage=Each Keeper replica's data volume
			// +ui:label=Storage
			storage: *"5Gi" | string
		}
	}
}
