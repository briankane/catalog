placement: {
	type:        "component"
	alias:       "OCM Placement"
	description: "Chooses clusters for an Application with an Open Cluster Management Placement: from the cluster sets bound to the Application's namespace, by labels, claims and a count, ranked by prioritizers. The ocm deploy step delivers to what it chose."
	attributes: {
		workload: {
			definition: {apiVersion: "cluster.open-cluster-management.io/v1beta1", kind: "Placement"}
			type: "placements.cluster.open-cluster-management.io"
		}
		status: {
			healthPolicy: #"""
				_conds: *context.output.status.conditions | []
				isHealth: len([for c in _conds if c.type == "PlacementSatisfied" && c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_conds: *context.output.status.conditions | []
				_sat: [for c in _conds if c.type == "PlacementSatisfied" {c}, {type: "", status: "", reason: ""}][0]
				_n: *context.output.status.numberOfSelectedClusters | 0
				_want: *context.output.spec.numberOfClusters | 0
				_count: [if _want > 0 {"\(_n) of \(_want) clusters selected"}, "\(_n) clusters selected"][0]
				message: [
					if _sat.type == "" {"Waiting for OCM to place it"},
					if _sat.status == "True" {_count},
					"\(_count): \(_sat.reason)",
				][0]
				"""#
			details: #"""
				if context.output.status.numberOfSelectedClusters != _|_ {selected: "\(context.output.status.numberOfSelectedClusters)"}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "cluster.open-cluster-management.io/v1beta1"
		kind:       "Placement"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			if parameter.clusterSets != _|_ {clusterSets: parameter.clusterSets}
			if parameter.numberOfClusters != _|_ {numberOfClusters: parameter.numberOfClusters}
			if parameter.labels != _|_ || parameter.claims != _|_ {
				predicates: [{requiredClusterSelector: {
					if parameter.labels != _|_ {labelSelector: matchLabels: parameter.labels}
					if parameter.claims != _|_ {claimSelector: matchExpressions: [for k, v in parameter.claims {key: k, operator: "In", values: [v]}]}
				}}]
			}
			if parameter.prioritizers != _|_ {
				prioritizerPolicy: {
					mode: "Additive"
					configurations: [for p in parameter.prioritizers {
						scoreCoordinate: {type: "BuiltIn", builtIn: p.builtIn}
						weight: p.weight
					}]
				}
			}
			if parameter.tolerations != _|_ {
				tolerations: [for t in parameter.tolerations {
					key:      t.key
					operator: t.operator
					if t.value != _|_ {value: t.value}
					if t.effect != _|_ {effect: t.effect}
				}]
			}
		}
	}

	parameter: {
		// +usage=Cluster sets to choose from. Only sets bound to the Application's namespace by a ManagedClusterSetBinding are seen. Default: every set bound to it
		// +ui:label=Cluster Sets
		clusterSets?: [...string]
		// +usage=How many clusters to choose. Default: every cluster that matches
		// +ui:label=Number of Clusters
		numberOfClusters?: int & >=1
		// +usage=Choose only clusters with all of these labels
		// +ui:label=Cluster Labels
		labels?: [string]: string
		// +usage=Choose only clusters reporting these claims, which the cluster sets about itself (ClusterClaims), such as platform.open-cluster-management.io
		// +ui:advanced
		// +ui:label=Cluster Claims
		claims?: [string]: string
		// +usage=How to rank the clusters when choosing fewer than match. Balance spreads Applications across clusters, Steady keeps the clusters already chosen, ResourceAllocatableCPU and ResourceAllocatableMemory prefer the most free
		// +ui:advanced
		// +ui:label=Prioritizers
		// +ui:rowKey=builtIn
		prioritizers?: [...{
			// +usage=The prioritizer
			// +ui:label=Prioritizer
			builtIn: "Balance" | "Steady" | "ResourceAllocatableCPU" | "ResourceAllocatableMemory" | "Spread"
			// +usage=Its weight, from -10 to 10; negative prefers the lowest. Default: 1
			// +ui:label=Weight
			weight: *1 | int & >=-10 & <=10
		}]
		// +usage=Taints on clusters to tolerate, such as cluster.open-cluster-management.io/unreachable to keep a cluster chosen while it is offline
		// +ui:advanced
		// +ui:label=Tolerations
		tolerations?: [...{
			// +usage=The taint's key
			// +ui:label=Key
			key: string
			// +usage=Equal matches the value; Exists matches any
			// +ui:label=Operator
			operator: *"Equal" | "Exists"
			// +usage=The taint's value, with Equal
			// +ui:label=Value
			value?: string
			// +usage=The taint's effect to tolerate. Default: every effect
			// +ui:label=Effect
			effect?: "NoSelect" | "PreferNoSelect" | "NoSelectIfNew"
		}]
	}
}
