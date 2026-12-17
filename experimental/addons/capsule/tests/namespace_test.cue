import "vela/test"

_ns: {
	definition: "../crates/capsule/v1alpha1/definitions/namespace"
	context: {name: "payments-dev", namespace: "payments-apps"}
}

"a Namespace named for the component, labelled into the tenant": test.#ComponentRender & _ns & {
	parameter: tenant: "payments"
	expect: {
		output: {
			apiVersion: "v1"
			kind:       "Namespace"
			metadata: {
				name:       "payments-dev"
				namespace?: _|_
				labels: "capsule.clastix.io/tenant": "payments"
			}
		} @exact()
	}
}

"labels and annotations go on the namespace beside the tenant label": test.#ComponentRender & _ns & {
	parameter: {tenant: "payments", labels: {stage: "dev"}, annotations: {"owner.example.com/team": "payments"}}
	expect: output: metadata: {
		labels: {"capsule.clastix.io/tenant": "payments", stage: "dev"}
		annotations: {"owner.example.com/team": "payments"} @exact()
	}
}

"refuses a label that would move the namespace to another tenant": test.#ComponentRender & _ns & {
	parameter: {tenant: "payments", labels: "capsule.clastix.io/tenant": "search"}
	expect: error: =~"search"
}

"refuses a tenant name Kubernetes can't take": test.#ComponentRender & _ns & {
	parameter: tenant: "Payments"
	expect: error:     =~"Payments"
}

_owned: {
	metadata: {
		labels: "capsule.clastix.io/tenant": "payments"
		ownerReferences: [{apiVersion: "capsule.clastix.io/v1beta2", kind: "Tenant", name: "payments", uid: "1a2b", controller: true}]
	}
}

"healthy once Capsule has put it in the tenant": test.#ComponentStatus & _ns & {
	parameter: tenant: "payments"
	observed: output: _owned & {status: phase: "Active"}
	expect: {
		healthy: true
		message: "In tenant payments"
		details: tenant: "payments"
	}
}

"not healthy until Capsule owns it": test.#ComponentStatus & _ns & {
	parameter: tenant: "payments"
	observed: output: {metadata: labels: "capsule.clastix.io/tenant": "payments", status: phase: "Active"}
	expect: {
		healthy: false
		message: "Waiting for Capsule to put it in tenant payments"
	}
}

"not healthy while it is deleted": test.#ComponentStatus & _ns & {
	parameter: tenant: "payments"
	observed: output: _owned & {status: phase: "Terminating"}
	expect: {
		healthy: false
		message: "Terminating"
	}
}
