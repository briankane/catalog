"policy-exception": {
	type:        "trait"
	alias:       "Kyverno Policy Exception"
	description: "A Kyverno PolicyException letting this component's objects through the named policies, with the reason recorded and an optional expiry. Kyverno honours it only where the kyverno addon has policyExceptions on."
	attributes: {
		appliesToWorkloads: ["*"]
		// Kyverno checks the component's own objects against the policy on admission, so the exception goes in first.
		stage: "PreDispatch"
		status: {
			customStatus: #"""
				import "strings"

				$e: *context.outputs.exception | {}
				$names: [for p in *$e.spec.policyRefs | [] {p.name}]
				$until: [if $e.spec.expiresAt != _|_ {" until \($e.spec.expiresAt)"}, ""][0]
				message: "Excepts \(context.name) from \(strings.Join($names, ", "))\($until). Counts only where the kyverno addon has policyExceptions on"
				"""#
			details: #"""
				import "strings"

				policies: strings.Join([for p in *context.outputs.exception.spec.policyRefs | [] {p.name}], ",")
				if context.outputs.exception.spec.expiresAt != _|_ {expiresAt: context.outputs.exception.spec.expiresAt}
				"""#
		}
	}
}

template: {
	outputs: exception: {
		apiVersion: "policies.kyverno.io/v1"
		kind:       "PolicyException"
		metadata: {
			name:      "\(context.name)-policy-exception"
			namespace: context.namespace
			annotations: "policies.kyverno.io/description": parameter.reason
		}
		spec: {
			policyRefs: [for p in parameter.policies {kind: p.kind, name: p.name}]
			// Whatever namespace exceptions count in, this one reaches the component's own objects alone.
			matchConditions: [{
				name:       "application-namespace"
				expression: "has(object.metadata.namespace) && object.metadata.namespace == '\(context.namespace)'"
			}, {
				name:       "application-component"
				expression: "has(object.metadata.labels) && 'app.oam.dev/name' in object.metadata.labels && object.metadata.labels['app.oam.dev/name'] == '\(context.appName)' && 'app.oam.dev/component' in object.metadata.labels && object.metadata.labels['app.oam.dev/component'] == '\(context.name)'"
			}]
			reportResult: parameter.reportAs
			if parameter.expiresAt != _|_ {expiresAt: parameter.expiresAt}
		}
	}

	parameter: {
		// +usage=The policies the component's objects are let through, by kind and name
		// +ui:label=Policies
		// +ui:rowKey=name
		// +ui:itemLabel=name
		policies: [_, ...] & [...{
			// +usage=Kind of the policy. Default: NamespacedValidatingPolicy, as the validating-policy component makes by default
			// +ui:label=Kind
			kind: *"NamespacedValidatingPolicy" | "ValidatingPolicy" | "NamespacedImageValidatingPolicy" | "ImageValidatingPolicy" | "MutatingPolicy" | "NamespacedMutatingPolicy" | "GeneratingPolicy" | "NamespacedGeneratingPolicy"
			// +usage=Name of the policy: for one made by the validating-policy or image-policy component, the component's name
			// +ui:label=Name
			name: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		}]
		// +usage=Why the component is excepted, kept on the PolicyException for whoever reviews it
		// +ui:label=Reason
		reason: =~"[^\\s]"
		// +usage=When the exception stops counting, as an RFC 3339 time such as 2027-01-31T00:00:00Z. Leave empty for no expiry
		// +ui:label=Expires At
		// +ui:placeholder=2027-01-31T00:00:00Z
		expiresAt?: =~"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\\.[0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$"
		// +usage=What the policy reports show for the excepted objects: skip, or pass
		// +ui:label=Report As
		// +ui:advanced
		reportAs: *"skip" | "pass"
	}
}
