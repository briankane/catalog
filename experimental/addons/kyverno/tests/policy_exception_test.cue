import "vela/test"

_pex: {
	definition: "../crates/kyverno/v1alpha1/definitions/policy-exception"
	context: {name: "orders", namespace: "shop", appName: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "orders"}
}

// The conditions every exception carries: the Application's namespace, then its own component, so it reaches nothing
// else whatever namespace exceptions count in.
_pinned: [
	{name: "application-namespace", expression: "has(object.metadata.namespace) && object.metadata.namespace == 'shop'"},
	{name: "application-component", expression: "has(object.metadata.labels) && 'app.oam.dev/name' in object.metadata.labels && object.metadata.labels['app.oam.dev/name'] == 'shop' && 'app.oam.dev/component' in object.metadata.labels && object.metadata.labels['app.oam.dev/component'] == 'orders'"},
]

"a PolicyException for the component, pinned to its labels in the Application's namespace": test.#TraitRender & _pex & {
	parameter: {
		policies: [{name: "require-team"}]
		reason: "orders predates the team label; tracked in SHOP-142"
	}
	expect: outputs: exception: {
		apiVersion: "policies.kyverno.io/v1"
		kind:       "PolicyException"
		metadata: {
			name:      "orders-policy-exception"
			namespace: "shop"
			annotations: {"policies.kyverno.io/description": "orders predates the team label; tracked in SHOP-142"} @exact()
		}
		spec: {
			policyRefs: [{kind: "NamespacedValidatingPolicy", name: "require-team"}] @exact()
			matchConditions: _pinned @exact()
			reportResult: "skip"
			expiresAt?:   _|_
		} @exact()
	}
}

"cluster policies by kind, an expiry, and reported as passing": test.#TraitRender & _pex & {
	parameter: {
		policies: [{kind: "ValidatingPolicy", name: "disallow-host-path"}, {kind: "ImageValidatingPolicy", name: "signed-images"}]
		reason:    "the log shipper reads /var/log from the node"
		expiresAt: "2027-01-31T00:00:00Z"
		reportAs:  "pass"
	}
	expect: outputs: exception: spec: {
		policyRefs: [{kind: "ValidatingPolicy", name: "disallow-host-path"}, {kind: "ImageValidatingPolicy", name: "signed-images"}] @exact()
		expiresAt:    "2027-01-31T00:00:00Z"
		reportResult: "pass"
	}
}

"refuses an exception with no reason": test.#TraitRender & _pex & {
	parameter: {policies: [{name: "require-team"}], reason: ""}
	expect: error: =~"reason"
}

"refuses an exception naming no policy": test.#TraitRender & _pex & {
	parameter: {policies: [], reason: "x"}
	expect: error: =~"policies"
}

"refuses an expiry that isn't an RFC 3339 time": test.#TraitRender & _pex & {
	parameter: {policies: [{name: "require-team"}], reason: "x", expiresAt: "next week"}
	expect: error: =~"next week"
}

"refuses a policy kind exceptions can't name": test.#TraitRender & _pex & {
	parameter: {policies: [{kind: "ClusterPolicy", name: "legacy"}], reason: "x"}
	expect: error: =~"ClusterPolicy"
}

"the status names the policies and the expiry": test.#TraitStatus & _pex & {
	parameter: {policies: [{name: "require-team"}, {kind: "ValidatingPolicy", name: "disallow-host-path"}], reason: "x", expiresAt: "2027-01-31T00:00:00Z"}
	expect: {
		healthy: true
		message: "Excepts orders from require-team, disallow-host-path until 2027-01-31T00:00:00Z. Counts only where the kyverno addon has policyExceptions on"
		details: {policies: "require-team,disallow-host-path", expiresAt: "2027-01-31T00:00:00Z"}
	}
}

"the status without an expiry": test.#TraitStatus & _pex & {
	parameter: {policies: [{name: "require-team"}], reason: "x"}
	expect: message: "Excepts orders from require-team. Counts only where the kyverno addon has policyExceptions on"
}

// Kyverno refuses the component's own objects until the exception exists, so the exception dispatches first.
"the exception dispatches before the component's own objects": test.#CrateRender & {
	crate: "../crates/kyverno"
	expect: definitions: TraitDefinition: "kyverno-v1alpha1-policy-exception": spec: stage: "PreDispatch"
}
