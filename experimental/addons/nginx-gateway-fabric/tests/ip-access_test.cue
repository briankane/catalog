import "vela/test"

_ip: {
	definition: "nginx/v1alpha1/ip-access"
	context: {name: "shop", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop"}
}

"allow lets the listed addresses in, and no one else": test.#TraitRender & _ip & {
	parameter: allow: ["10.0.0.0/8", "192.168.1.10"]
	expect: outputs: policy: {
		apiVersion: "gateway.nginx.org/v1alpha1"
		kind:       "AccessPolicy"
		metadata: name: "shop"
		spec: {
			targetRefs: [{group: "gateway.networking.k8s.io", kind: "HTTPRoute", name: "shop"}] @exact()
			action: "Allow"
			rules: [
				{name: "rule-1", source: {type: "IPAddress", ipAddress: address: "10.0.0.0/8"}},
				{name: "rule-2", source: {type: "IPAddress", ipAddress: address: "192.168.1.10"}},
			] @exact()
		}
	}
}

"deny keeps the listed addresses out": test.#TraitRender & _ip & {
	parameter: deny: ["203.0.113.0/24", "2001:db8::/32"]
	expect: outputs: policy: spec: {
		action: "Deny"
		rules: [
			{name: "rule-1", source: ipAddress: address: "203.0.113.0/24"},
			{name: "rule-2", source: ipAddress: address: "2001:db8::/32"},
		] @exact()
	}
}

"routeKind targets the component's GRPCRoute": test.#TraitRender & _ip & {
	parameter: {allow: ["10.0.0.0/8"], routeKind: "GRPCRoute"}
	expect: outputs: policy: spec: targetRefs: [{kind: "GRPCRoute", name: "shop"}] @exact()
}

"refuses allow and deny together": test.#TraitRender & _ip & {
	parameter: {allow: ["10.0.0.0/8"], deny: ["10.1.0.0/16"]}
	expect: error: =~"give allow or deny, not both"
}

"refuses neither": test.#TraitRender & _ip & {
	parameter: {}
	expect: error: =~"give the addresses to allow, or those to deny"
}

"refuses an empty list": test.#TraitRender & _ip & {
	parameter: allow: []
	expect: error: =~"give the addresses to allow, or those to deny"
}

"refuses something that isn't an address or a CIDR": test.#TraitRender & _ip & {
	parameter: allow: ["office.example.com"]
	expect: error: =~"office.example.com"
}

"healthy once NGINX Gateway Fabric accepts it": test.#TraitStatus & _ip & {
	parameter: allow: ["10.0.0.0/8"]
	observed: outputs: policy: status: ancestors: [{ancestorRef: name: "edge", conditions: [{type: "Accepted", status: "True", reason: "Accepted", message: ""}]}]
	expect: {healthy: true, message: "Accepted on Gateway edge", details: {route: "HTTPRoute shop", action: "Allow", sources: "10.0.0.0/8"}}
}

"a refusal is unhealthy, with its message": test.#TraitStatus & _ip & {
	parameter: deny: ["10.0.0.0/8"]
	observed: outputs: policy: status: ancestors: [{ancestorRef: name: "edge", conditions: [{type: "Accepted", status: "False", reason: "TargetNotFound", message: ""}]}]
	expect: {healthy: false, message: "Accepted: TargetNotFound"}
}

"waits while no NGINX Gateway Fabric Gateway has the route": test.#TraitStatus & _ip & {
	parameter: allow: ["10.0.0.0/8", "192.168.0.0/16"]
	observed: outputs: policy: status: {}
	expect: {
		healthy: false
		message: "Waiting for NGINX Gateway Fabric: it reports on the policy once HTTPRoute shop is attached to one of its Gateways"
		details: sources: "10.0.0.0/8,192.168.0.0/16"
	}
}
