propagation: {
	type:        "trait"
	alias:       "Karmada Propagation"
	description: "Places the component's objects onto Karmada members, for a component an Application delivers to the karmada addon's control plane: by member name or label, duplicated on each or with the replicas divided, with failover to another member. A namespace places onto the members its member-grants name."
	attributes: {
		appliesToWorkloads: ["*"]
		podDisruptive: false
		// A trait's status sees only its own outputs; the workload's health is what Karmada aggregates onto it.
		status: {
			customStatus: #"""
				import "strings"

				$where: [
					if parameter.clusters != _|_ {"onto \(strings.Join(parameter.clusters, ", "))"},
					"onto members labelled \(strings.Join([for k, v in parameter.labelSelector {"\(k)=\(v)"}], ","))",
				][0]
				message: "Placed through Karmada \($where), \(*parameter.replicas.mode | "duplicated")"
				"""#
		}
	}
}

template: {
	parameter: {
		// +usage=Members to place onto, by name
		// +ui:label=Members
		clusters?: [...string]
		// +usage=Members to place onto, by their labels in Karmada (a member-grant's labels)
		// +ui:label=Member Labels
		labelSelector?: [string]: string
		// +usage=Members never to place onto, by name
		// +ui:advanced
		// +ui:label=Exclude
		exclude?: [...string]
		// +usage=Spread over members, regions, zones or providers: at least min and at most max of them
		// +ui:advanced
		// +ui:label=Spread
		spread?: [...{
			// +usage=What to spread over
			by: *"cluster" | "region" | "zone" | "provider"
			// +usage=At least this many
			min: *1 | int & >=1
			// +usage=At most this many
			max?: int & >=1
		}]
		// +usage=How replicas go to the members: duplicated runs the component's replicas on each; divided shares them out, by the weights given, or else by how many each member has room for
		// +ui:label=Replicas
		replicas?: {
			// +usage=duplicated or divided
			// +ui:label=Mode
			mode: *"duplicated" | "divided"
			// +usage=Each member's share, with divided
			// +ui:label=Weights
			// +ui:showWhen=mode=divided
			weights?: [...{
				// +usage=The member
				cluster: string
				// +usage=Its share
				weight: int & >=1
			}]
		}
		// +usage=Move the workload to another member when it stays unhealthy on one
		// +ui:advanced
		// +ui:label=Failover
		failover?: {
			// +usage=How long it may stay unhealthy first, in seconds
			// +ui:label=Toleration Seconds
			tolerationSeconds: *300 | int & >=0
			// +usage=Gracefully keeps the old copy until the new one is healthy; Directly deletes it first; Never leaves it
			// +ui:label=Purge Mode
			purgeMode: *"Gracefully" | "Directly" | "Never"
			// +usage=With Gracefully, the longest the old copy stays, in seconds
			// +ui:label=Grace Period Seconds
			gracePeriodSeconds?: int & >=1
		}
		// +usage=What to do when a member already has an object of the same name: Abort leaves it and fails the placement; Overwrite takes it over
		// +ui:advanced
		// +ui:label=Conflict Resolution
		conflictResolution: *"Abort" | "Overwrite"
		// +usage=Propagate what the workload depends on too, such as the ConfigMaps and Secrets a Deployment mounts
		// +ui:advanced
		// +ui:label=Propagate Dependencies
		propagateDeps: *true | bool
	}

	let IsApp = context.output.apiVersion == "core.oam.dev/v1beta1" && context.output.kind == "Application"
	let Divided = [if parameter.replicas != _|_ {parameter.replicas.mode == "divided"}, false][0]
	errs: [
		if parameter.clusters == _|_ && parameter.labelSelector == _|_ {
			"propagation needs clusters or labelSelector: a policy naming neither places onto every member"
		},
		if IsApp if Divided {
			"an Application isn't divided: its replicas are its components', which each member's KubeVela runs. Leave replicas duplicated"
		},
		if parameter.spread != _|_ if len([for s in parameter.spread if s.by != "cluster" {s}]) > 0 if len([for s in parameter.spread if s.by == "cluster" {s}]) == 0 {
			"spread by region, zone or provider needs a spread by cluster beside it, as Karmada does"
		},
		if !Divided if parameter.replicas != _|_ if parameter.replicas.weights != _|_ {
			"replicas.weights needs replicas.mode divided"
		},
	]

	// The component's own objects, the workload first, and the objects the traits before this one rendered.
	// KubeVela names the workload after the component when the definition leaves it unnamed, as webservice does.
	let Workload = {
		apiVersion: context.output.apiVersion
		kind:       context.output.kind
		metadata: name: [if context.output.metadata.name != _|_ {context.output.metadata.name}, context.name][0]
	}
	let Selected = [Workload, for _, o in *context.outputs | {} if o.apiVersion !~ "^policy\\.karmada\\.io/" {o}]
	outputs: "karmada-propagation": {
		apiVersion: "policy.karmada.io/v1alpha1"
		kind:       "PropagationPolicy"
		metadata: name: context.name
		spec: {
			resourceSelectors: [for o in Selected {apiVersion: o.apiVersion, kind: o.kind, name: o.metadata.name}]
			propagateDeps:      parameter.propagateDeps
			conflictResolution: parameter.conflictResolution
			placement: {
				clusterAffinity: {
					if parameter.clusters != _|_ {clusterNames: parameter.clusters}
					if parameter.labelSelector != _|_ {labelSelector: matchLabels: parameter.labelSelector}
					if parameter.exclude != _|_ {exclude: parameter.exclude}
				}
				if parameter.spread != _|_ {
					spreadConstraints: [for s in parameter.spread {
						spreadByField: s.by
						minGroups:     s.min
						if s.max != _|_ {maxGroups: s.max}
					}]
				}
				if !Divided {
					replicaScheduling: replicaSchedulingType: "Duplicated"
				}
				if Divided {
					replicaScheduling: {
						replicaSchedulingType:     "Divided"
						replicaDivisionPreference: "Weighted"
						if parameter.replicas.weights != _|_ {
							weightPreference: staticWeightList: [for w in parameter.replicas.weights {targetCluster: clusterNames: [w.cluster], weight: w.weight}]
						}
						if parameter.replicas.weights == _|_ {
							weightPreference: dynamicWeight: "AvailableReplicas"
						}
					}
				}
			}
			if parameter.failover != _|_ {
				failover: application: {
					decisionConditions: tolerationSeconds: parameter.failover.tolerationSeconds
					purgeMode: parameter.failover.purgeMode
					if parameter.failover.gracePeriodSeconds != _|_ {gracePeriodSeconds: parameter.failover.gracePeriodSeconds}
				}
			}
		}
	}
}
