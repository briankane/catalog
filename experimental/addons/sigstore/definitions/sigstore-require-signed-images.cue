import "list"

"sigstore-require-signed-images": {
	type:        "policy"
	description: "Has policy-controller check every component's pods against an image policy that applies to opted-in workloads, by giving each component of a type with pods the sigstore/v1alpha1/signed-images trait."
	annotations: {}
	labels: {}
	attributes: {
		scope:    "Application"
		priority: 100
	}
}

template: {
	// The PolicyDefinition webhook compiles the template with no Application, so appComponents may be absent.
	_components: *context.appComponents | []
	_trait: "sigstore/v1alpha1/signed-images"
	_has: {for c in _components {(c.name): len([for t in *c.traits | [] if t.type == _trait {t}]) > 0}}

	output: components: [for c in _components {
		[if list.Contains(parameter.componentTypes, c.type) && !_has[c.name] {
			{for k, v in c if k != "traits" {(k): v}}
			traits: [for t in *c.traits | [] {t}, {type: _trait, properties: policy: parameter.policy}]
		}, c][0]
	}]

	parameter: {
		// +usage=The image policy to check the pods against: the name of an image-policy component with appliesTo opted-in, from your platform team
		// +ui:label=Image Policy
		// +ui:placeholder=platform-signed
		policy: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$" & =~"^.{1,63}$"
		// +usage=The component types whose pods are checked: KubeVela's own types with pods by default. A component that already has the signed-images trait keeps its own
		// +ui:label=Component Types
		componentTypes: *["webservice", "worker", "task", "cron-task", "daemon", "statefulset"] | [...string]
	}
}
