namespace: {
	type:        "component"
	alias:       "Capsule Namespace"
	description: "A namespace in a Capsule tenant. Capsule takes it only from an owner of that tenant or a Capsule administrator, so KubeVela must apply as one: with --authentication-with-user, as the user who wrote the Application. Removing the component deletes the namespace and everything in it."
	attributes: {
		workload: {
			definition: {
				apiVersion: "v1"
				kind:       "Namespace"
			}
			type: "namespaces"
		}
		status: {
			healthPolicy: #"""
				_t: *context.output.metadata.labels["capsule.clastix.io/tenant"] | ""
				_owned: len([for r in *context.output.metadata.ownerReferences | [] if r.kind == "Tenant" if r.name == _t {r}]) > 0
				_active: (*context.output.status.phase | "") == "Active"
				isHealth: _owned && _active
				"""#
			customStatus: #"""
				$t: *context.output.metadata.labels["capsule.clastix.io/tenant"] | parameter.tenant
				$owned: [for r in *context.output.metadata.ownerReferences | [] if r.kind == "Tenant" if r.name == $t {r}]
				$phase: *context.output.status.phase | ""
				message: [
					if $phase == "Terminating" {"Terminating"},
					if len($owned) > 0 {"In tenant \($t)"},
					"Waiting for Capsule to put it in tenant \($t)",
				][0]
				"""#
			details: #"""
				tenant: *context.output.metadata.labels["capsule.clastix.io/tenant"] | parameter.tenant
				"""#
		}
	}
}

template: {
	let Tenant = "capsule.clastix.io/tenant"

	errs: [
		if parameter.labels != _|_ if parameter.labels[Tenant] != _|_ if parameter.labels[Tenant] != parameter.tenant {
			"labels: \(Tenant) is set from tenant, and \(parameter.labels[Tenant]) would put the namespace in another"
		},
	]

	output: {
		apiVersion: "v1"
		kind:       "Namespace"
		metadata: {
			name: context.name
			labels: {
				if parameter.labels != _|_ for k, v in parameter.labels if k != Tenant {"\(k)": v}
				"\(Tenant)": parameter.tenant
			}
			if parameter.annotations != _|_ {annotations: parameter.annotations}
		}
	}

	parameter: {
		// +usage=The Capsule tenant the namespace belongs to, by name
		// +ui:label=Tenant
		// +ui:placeholder=payments
		tenant: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		// +usage=More labels on the namespace. A tenant may refuse labels it forbids
		// +ui:label=Labels
		labels?: [string]: string
		// +usage=Annotations on the namespace. A tenant may refuse annotations it forbids
		// +ui:label=Annotations
		// +ui:advanced
		annotations?: [string]: string
	}
}
