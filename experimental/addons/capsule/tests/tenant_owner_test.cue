import "vela/test"

_owner: {
	definition: "../crates/capsule/v1alpha1/definitions/tenant-owner"
	context: {name: "ci-deployer", namespace: "platform"}
}

"a cluster-scoped TenantOwner named for the component, labelled for the tenants that select it": test.#ComponentRender & _owner & {
	parameter: {kind: "ServiceAccount", name: "system:serviceaccount:ci:deployer", labels: team: "payments"}
	expect: {
		output: {
			apiVersion: "capsule.clastix.io/v1beta2"
			kind:       "TenantOwner"
			metadata: {name: "ci-deployer", labels: team: "payments"}
			spec: {kind: "ServiceAccount", name: "system:serviceaccount:ci:deployer", aggregate: true} @exact()
		} @exact()
	}
}

"cluster roles replace Capsule's, and aggregate off leaves Capsule users to the CapsuleConfiguration": test.#ComponentRender & _owner & {
	parameter: {name: "payments-leads", clusterRoles: ["admin"], aggregate: false, labels: team: "payments"}
	expect: output: {
		spec: {kind: "Group", name: "payments-leads", clusterRoles: ["admin"], aggregate: false} @exact()
	}
}

"refuses an owner no tenant could select": test.#ComponentRender & _owner & {
	parameter: name: "payments-leads"
	expect: error:   =~"labels"
}

_ready: {type: "Ready", status: "True", reason: "Succeeded", message: "reconciled", lastTransitionTime: "2026-12-17T12:00:00Z"}

"healthy once Ready, naming the tenants that select it": test.#ComponentStatus & _owner & {
	parameter: {name: "payments-leads", labels: team: "payments"}
	observed: output: status: {conditions: [_ready], tenants: ["payments", "payments-eu"]}
	expect: {
		healthy: true
		message: "Owns payments, payments-eu"
		details: tenants: "payments,payments-eu"
	}
}

"healthy but owning nothing until a tenant selects its labels": test.#ComponentStatus & _owner & {
	parameter: {name: "payments-leads", labels: team: "payments"}
	observed: output: status: conditions: [_ready]
	expect: {
		healthy: true
		message: "Owns no tenant yet: no tenant selects its labels"
		details: tenants: ""
	}
}

"not healthy while Ready is false": test.#ComponentStatus & _owner & {
	parameter: {name: "payments-leads", labels: team: "payments"}
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "Failed", message: "cluster role admins not found", lastTransitionTime: "2026-12-17T12:00:00Z"}]
	expect: {
		healthy: false
		message: "cluster role admins not found"
	}
}

"not healthy before Capsule reports on it": test.#ComponentStatus & _owner & {
	parameter: {name: "payments-leads", labels: team: "payments"}
	observed: output: {}
	expect: {healthy: false, message: "Waiting for Capsule"}
}
