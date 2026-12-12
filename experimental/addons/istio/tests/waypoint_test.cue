import "vela/test"

_wp: {
	definition: "istio/v1alpha1/waypoint"
	context: {name: "shop-waypoint", namespace: "shop"}
}

"by default, a waypoint for the namespace's service traffic on the default revision": test.#ComponentRender & _wp & {
	parameter: {}
	expect: output: {
		apiVersion: "gateway.networking.k8s.io/v1"
		kind:       "Gateway"
		metadata: {
			name:      "shop-waypoint"
			namespace: "shop"
			labels: {"istio.io/waypoint-for": "service", "istio.io/rev": "default"} @exact()
		}
		spec: {
			gatewayClassName: "istio-waypoint"
			listeners: [{name: "mesh", port: 15008, protocol: "HBONE"}] @exact()
		} @exact()
	}
}

"for workload traffic, on the canary revision": test.#ComponentRender & _wp & {
	parameter: {for: "workload", revision: "canary"}
	expect: output: metadata: labels: {"istio.io/waypoint-for": "workload", "istio.io/rev": "canary"} @exact()
}

"healthy once Istio has programmed it": test.#ComponentStatus & _wp & {
	parameter: {}
	observed: output: status: conditions: [{type: "Accepted", status: "True", reason: "Accepted"}, {type: "Programmed", status: "True", reason: "Programmed", message: "Resource programmed, assigned to service(s) shop-waypoint.shop.svc.cluster.local:15008"}]
	expect: {healthy: true, message: "Waypoint for service traffic in shop", details: {for: "service", revision: "default"}}
}

"waiting while no controller has taken it": test.#ComponentStatus & _wp & {
	parameter: {}
	observed: output: status: conditions: [{type: "Accepted", status: "Unknown", reason: "Pending", message: "Waiting for controller"}, {type: "Programmed", status: "Unknown", reason: "Pending", message: "Waiting for controller"}]
	expect: {healthy: false, message: "Waiting for Istio to program it: the istio-waypoint GatewayClass exists only with the addon's dataPlane ambient"}
}

"waiting with no status at all": test.#ComponentStatus & _wp & {
	parameter: {}
	expect: {healthy: false, message: =~"^Waiting for Istio to program it"}
}

"unhealthy with Istio's reason when it can't program it": test.#ComponentStatus & _wp & {
	parameter: {}
	observed: output: status: conditions: [{type: "Programmed", status: "False", reason: "Invalid", message: "Failed to apply waypoint deployment"}]
	expect: {healthy: false, message: "Not programmed: Failed to apply waypoint deployment"}
}
