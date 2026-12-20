override: {
	type:        "trait"
	alias:       "Karmada Override"
	description: "Changes the component's workload on some Karmada members: its image's registry or tag, a container's arguments, labels, annotations or replicas. For a component placed through the propagation trait."
	attributes: {
		appliesToWorkloads: ["*"]
		podDisruptive: false
		status: {
			customStatus: #"""
				import "strings"

				message: "Overridden on \(len(parameter.rules)) rule\([if len(parameter.rules) != 1 {"s"}, ""][0]): \(strings.Join([for r in parameter.rules {r.name}], ", "))"
				"""#
		}
	}
}

template: {
	parameter: {
		// +usage=What to change, on which members, each rule named
		// +ui:label=Rules
		rules: [...{
			// +usage=The rule's name
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=The members it applies on
			// +ui:label=Members
			clusters: [string, ...string]
			// +usage=The image's registry or tag there, for every container
			// +ui:label=Image
			image?: {
				// +usage=Registry, such as mirror.eu-west.example
				registry?: string
				// +usage=Tag
				tag?: string
			}
			// +usage=Arguments to add to a container there
			// +ui:advanced
			// +ui:label=Arguments
			args?: {
				// +usage=The container
				container: string
				// +usage=The arguments to add
				add: [...string]
			}
			// +usage=Labels to set on the workload there
			// +ui:advanced
			labels?: [string]: string
			// +usage=Annotations to set on the workload there
			// +ui:advanced
			annotations?: [string]: string
			// +usage=Replicas there, for a duplicated workload
			// +ui:label=Replicas
			replicas?: int & >=0
		}]
	}

	errs: [
		for r in parameter.rules if r.image == _|_ && r.args == _|_ && r.labels == _|_ && r.annotations == _|_ && r.replicas == _|_ {
			"rule \(r.name) changes nothing: give it an image, args, labels, annotations or replicas"
		},
	]

	outputs: "karmada-override": {
		apiVersion: "policy.karmada.io/v1alpha1"
		kind:       "OverridePolicy"
		metadata: name: context.name
		spec: {
			resourceSelectors: [{apiVersion: context.output.apiVersion, kind: context.output.kind, name: [if context.output.metadata.name != _|_ {context.output.metadata.name}, context.name][0]}]
			overrideRules: [for r in parameter.rules {
				targetCluster: clusterNames: r.clusters
				overriders: {
					if r.image != _|_ {
						imageOverrider: [
							if r.image.registry != _|_ {component: "Registry", operator: "replace", value: r.image.registry},
							if r.image.tag != _|_ {component: "Tag", operator: "replace", value: r.image.tag},
						]
					}
					if r.args != _|_ {
						argsOverrider: [{containerName: r.args.container, operator: "add", value: r.args.add}]
					}
					if r.labels != _|_ {
						labelsOverrider: [{operator: "add", value: r.labels}]
					}
					if r.annotations != _|_ {
						annotationsOverrider: [{operator: "add", value: r.annotations}]
					}
					if r.replicas != _|_ {
						plaintext: [{path: "/spec/replicas", operator: "replace", value: r.replicas}]
					}
				}
			}]
		}
	}
}
