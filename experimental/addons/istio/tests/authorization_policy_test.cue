import "vela/test"

_ap: {
	definition: "istio/v1alpha1/authorization-policy"
	context: {name: "backend", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "backend", spec: template: spec: containers: [{name: "backend", image: "backend"}]}
}

"allows the frontend's service account to reach the component, at the workload": test.#TraitRender & _ap & {
	parameter: rules: [{from: serviceAccounts: [{name: "frontend"}]}]
	expect: outputs: "authorization-policy": {
		apiVersion: "security.istio.io/v1"
		kind:       "AuthorizationPolicy"
		metadata: {name: "backend", namespace: "shop"}
		spec: {
			selector: {
				matchLabels: {"app.oam.dev/component": "backend"} @exact()
			}
			action: "ALLOW"
			rules: [{from: [{source: {principals: ["*/ns/shop/sa/frontend"]} @exact()}] @exact()}] @exact()
		} @exact()
	}
}

"sources and operations, as Istio writes them": test.#TraitRender & _ap & {
	parameter: {
		action: "DENY"
		rules: [{
			from: {serviceAccounts: [{name: "batch", namespace: "jobs"}], namespaces: ["ops"], ipBlocks: ["10.0.0.0/8"]}
			to: {ports: [8080], methods: ["POST", "DELETE"], paths: ["/admin/*"]}
		}]
	}
	expect: outputs: "authorization-policy": spec: {
		action: "DENY"
		rules: [{
			from: [{source: {principals: ["*/ns/jobs/sa/batch"], namespaces: ["ops"], ipBlocks: ["10.0.0.0/8"]} @exact()}] @exact()
			to: [{operation: {ports: ["8080"], methods: ["POST", "DELETE"], paths: ["/admin/*"]} @exact()}] @exact()
		}] @exact()
	}
}

"at the waypoint, the policy targets the component's Service": test.#TraitRender & _ap & {
	parameter: {at: "waypoint", rules: [{to: methods: ["GET"]}]}
	expect: outputs: "authorization-policy": spec: {
		targetRefs: [{kind: "Service", group: "", name: "backend"}] @exact()
		selector?: _|_
		action:    "ALLOW"
		rules: [{to: [{operation: {methods: ["GET"]} @exact()}]}] @exact()
	}
}

"denyAll denies everything to the component": test.#TraitRender & _ap & {
	parameter: denyAll: true
	expect: outputs: "authorization-policy": spec: {
		selector: matchLabels: "app.oam.dev/component": "backend"
		action?: _|_
		rules?:  _|_
	}
}

"ALLOW with no rules is refused, since it denies everything": test.#TraitRender & _ap & {
	parameter: {}
	expect: error: =~"an ALLOW policy with no rules denies every request: add rules, or set denyAll to mean it"
}

"denyAll beside rules is refused": test.#TraitRender & _ap & {
	parameter: {denyAll: true, rules: [{from: namespaces: ["ops"]}]}
	expect: error: =~"denyAll takes no rules: it denies every request"
}

"a rule with neither from nor to is refused, as it matches every request": test.#TraitRender & _ap & {
	parameter: rules: [{}]
	expect: error: =~"rule 1 has neither from nor to, so it matches every request: say who or what it allows"
}

_apStatus: {
	definition: "fixtures/webservice"
	context: {name: "backend", namespace: "shop"}
	parameter: image: "backend:1.0"
	_trait: {...}
	traits: [{definition: "istio/v1alpha1/authorization-policy", parameter: _trait}]
}

"enforced by ztunnel": test.#ComponentStatus & _apStatus & {
	_trait: rules: [{from: serviceAccounts: [{name: "frontend"}]}]
	observed: traits: "istio-v1alpha1-authorization-policy": outputs: "authorization-policy": status: conditions: [{type: "ZtunnelAccepted", status: "True", reason: "Accepted", message: "attached to ztunnel"}]
	expect: traits: "istio-v1alpha1-authorization-policy": {healthy: true, message: "ALLOW policy enforced by ztunnel", details: {action: "ALLOW", at: "workload"}}
}

"an HTTP rule ztunnel can't enforce is unhealthy, with Istio's reason": test.#ComponentStatus & _apStatus & {
	_trait: rules: [{to: methods: ["GET"]}]
	observed: traits: "istio-v1alpha1-authorization-policy": outputs: "authorization-policy": status: conditions: [{
		type:    "ZtunnelAccepted"
		status:  "False"
		reason:  "UnsupportedValue"
		message: "ztunnel does not support HTTP attributes (found: methods). In ambient mode you must use a waypoint proxy to enforce HTTP rules."
	}]
	expect: traits: "istio-v1alpha1-authorization-policy": {
		healthy: false
		message: "Not enforced by ztunnel: ztunnel does not support HTTP attributes (found: methods). In ambient mode you must use a waypoint proxy to enforce HTTP rules. Set at to waypoint, with a waypoint for the component"
	}
}

// Istio 1.32 accepts the policy (status True) with the HTTP rules dropped, as it writes on a cluster.
"an HTTP rule ztunnel drops from an accepted policy is unhealthy, with Istio's reason": test.#ComponentStatus & _apStatus & {
	_trait: rules: [{to: methods: ["GET"]}]
	observed: traits: "istio-v1alpha1-authorization-policy": outputs: "authorization-policy": status: conditions: [{
		type:    "ZtunnelAccepted"
		status:  "True"
		reason:  "UnsupportedValue"
		message: "ztunnel does not support HTTP attributes (found: methods). In ambient mode you must use a waypoint proxy to enforce HTTP rules. Within an ALLOW policy, rules matching HTTP attributes are omitted. This will be more restrictive than requested."
	}]
	expect: traits: "istio-v1alpha1-authorization-policy": {
		healthy: false
		message: "Not enforced by ztunnel: ztunnel does not support HTTP attributes (found: methods). In ambient mode you must use a waypoint proxy to enforce HTTP rules. Within an ALLOW policy, rules matching HTTP attributes are omitted. This will be more restrictive than requested. Set at to waypoint, with a waypoint for the component"
	}
}

"enforced by the waypoint": test.#ComponentStatus & _apStatus & {
	_trait: {at: "waypoint", rules: [{to: methods: ["GET"]}]}
	observed: traits: "istio-v1alpha1-authorization-policy": outputs: "authorization-policy": status: conditions: [{type: "WaypointAccepted", status: "True", reason: "Accepted", message: "bound to shop/shop-waypoint"}]
	expect: traits: "istio-v1alpha1-authorization-policy": {healthy: true, message: "ALLOW policy enforced by the waypoint (bound to shop/shop-waypoint)"}
}

"no waypoint to take it is unhealthy": test.#ComponentStatus & _apStatus & {
	_trait: {at: "waypoint", rules: [{to: methods: ["GET"]}]}
	observed: traits: "istio-v1alpha1-authorization-policy": outputs: "authorization-policy": status: conditions: [{type: "WaypointAccepted", status: "False", reason: "TargetNotFound", message: "not bound to a waypoint"}]
	expect: traits: "istio-v1alpha1-authorization-policy": {healthy: false, message: "Not accepted by a waypoint: not bound to a waypoint. Give the component a waypoint with the mesh trait"}
}

"an error from Istio's analysis is unhealthy": test.#ComponentStatus & _apStatus & {
	_trait: rules: [{from: serviceAccounts: [{name: "frontend"}]}]
	observed: traits: "istio-v1alpha1-authorization-policy": outputs: "authorization-policy": status: validationMessages: [{level: "ERROR", type: {code: "IST0101", name: "ReferencedResourceNotFound"}}]
	expect: traits: "istio-v1alpha1-authorization-policy": {healthy: false, message: "Istio's analysis: IST0101 ReferencedResourceNotFound"}
}

"no status, as in sidecar mode, is healthy and says so": test.#ComponentStatus & _apStatus & {
	_trait: action: "AUDIT"
	expect: traits: "istio-v1alpha1-authorization-policy": {healthy: true, message: "AUDIT policy applied (sidecars report no enforcement status)"}
}
