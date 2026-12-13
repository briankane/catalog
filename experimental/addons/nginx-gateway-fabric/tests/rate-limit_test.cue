import "vela/test"

_rl: {
	definition: "nginx/v1alpha1/rate-limit"
	context: {name: "shop", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop"}
}

"limits the component's HTTPRoute, named after it, per client address": test.#TraitRender & _rl & {
	parameter: rate: "10r/s"
	expect: outputs: policy: {
		apiVersion: "gateway.nginx.org/v1alpha1"
		kind:       "RateLimitPolicy"
		metadata: name: "shop"
		spec: {
			targetRefs: [{group: "gateway.networking.k8s.io", kind: "HTTPRoute", name: "shop"}] @exact()
			rateLimit: {
				local: rules: [{rate: "10r/s", key: "$binary_remote_addr", burst?: _|_, delay?: _|_, noDelay?: _|_, zoneSize?: _|_}] @exact()
				rejectCode?: _|_
				dryRun?:     _|_
			}
		}
	}
}

"burst, noDelay, a key, the reject code, a zone and dry run": test.#TraitRender & _rl & {
	parameter: {rate: "600r/m", burst: 20, noDelay: true, key: "$http_x_api_key", rejectCode: 429, zoneSize: "20m", dryRun: true}
	expect: outputs: policy: spec: rateLimit: {
		local: rules: [{rate: "600r/m", burst: 20, noDelay: true, key: "$http_x_api_key", zoneSize: "20m", delay?: _|_}] @exact()
		rejectCode: 429
		dryRun:     true
	}
}

"delay passes through without noDelay": test.#TraitRender & _rl & {
	parameter: {rate: "10r/s", burst: 20, delay: 5}
	expect: outputs: policy: spec: rateLimit: local: rules: [{delay: 5, noDelay?: _|_}]
}

"routeKind targets the component's GRPCRoute": test.#TraitRender & _rl & {
	parameter: {rate: "10r/s", routeKind: "GRPCRoute"}
	expect: outputs: policy: spec: targetRefs: [{group: "gateway.networking.k8s.io", kind: "GRPCRoute", name: "shop"}] @exact()
}

"refuses a rate NGINX can't read": test.#TraitRender & _rl & {
	parameter: rate: "10/s"
	expect: error:   =~"10/s"
}

"refuses noDelay beside delay": test.#TraitRender & _rl & {
	parameter: {rate: "10r/s", burst: 20, delay: 5, noDelay: true}
	expect: error: =~"give delay or noDelay, not both"
}

"refuses a reject code outside 400 to 599": test.#TraitRender & _rl & {
	parameter: {rate: "10r/s", rejectCode: 302}
	expect: error: =~"302"
}

"refuses a zone size NGINX can't read": test.#TraitRender & _rl & {
	parameter: {rate: "10r/s", zoneSize: "10MB"}
	expect: error: =~"10MB"
}

"healthy once NGINX Gateway Fabric accepts it on every Gateway": test.#TraitStatus & _rl & {
	parameter: {rate: "10r/s", burst: 20}
	observed: outputs: policy: status: ancestors: [{ancestorRef: {group: "gateway.networking.k8s.io", kind: "HTTPRoute", name: "shop", namespace: "shop"}, controllerName: "gateway.nginx.org/nginx-gateway-controller", conditions: [{type: "Accepted", status: "True", reason: "Accepted", message: "The Policy is accepted"}]}]
	expect: {healthy: true, message: "Accepted on HTTPRoute shop", details: {route: "HTTPRoute shop", rate: "10r/s", burst: "20"}}
}

"a refusal from NGINX Gateway Fabric is unhealthy, with its message": test.#TraitStatus & _rl & {
	parameter: rate: "10r/s"
	observed: outputs: policy: status: ancestors: [{ancestorRef: {group: "gateway.networking.k8s.io", kind: "HTTPRoute", name: "shop", namespace: "shop"}, conditions: [{type: "Accepted", status: "False", reason: "Conflicted", message: "Conflicts with another RateLimitPolicy"}]}]
	expect: {healthy: false, message: "Accepted: Conflicts with another RateLimitPolicy"}
}

"waits while no NGINX Gateway Fabric Gateway has the route": test.#TraitStatus & _rl & {
	parameter: rate: "10r/s"
	observed: outputs: policy: status: {}
	expect: {
		healthy: false
		message: "Waiting for NGINX Gateway Fabric: it reports on the policy once HTTPRoute shop is attached to one of its Gateways"
		details: {route: "HTTPRoute shop", rate: "10r/s", burst?: _|_}
	}
}

"accepted but not yet programmed into NGINX is unhealthy": test.#TraitStatus & _rl & {
	parameter: rate: "10r/s"
	observed: outputs: policy: status: ancestors: [{ancestorRef: {kind: "HTTPRoute", name: "shop"}, conditions: [{type: "Accepted", status: "True", reason: "Accepted", message: "The Policy is accepted"}, {type: "Programmed", status: "False", reason: "Pending", message: "Waiting for the data plane"}]}]
	expect: {healthy: false, message: "Programmed: Waiting for the data plane"}
}
