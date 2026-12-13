import "vela/test"

_lb: {
	definition: "metallb/v1alpha1/load-balancer"
	context: {name: "shop", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop"}
}

"a LoadBalancer Service of its own, selecting the component's pods": test.#TraitRender & _lb & {
	parameter: ports: [{port: 80, targetPort: 8080}]
	expect: outputs: service: {
		apiVersion: "v1"
		kind:       "Service"
		metadata: {name: "shop-lb", annotations?: _|_}
		spec: {
			type: "LoadBalancer"
			selector: {"app.oam.dev/component": "shop"} @exact()
			ports: [{name: "tcp-80", port: 80, targetPort: 8080, protocol: "TCP"}] @exact()
			externalTrafficPolicy: "Cluster"
			loadBalancerClass?:    _|_
		} @exact()
	}
}

"a port's target defaults to the port, and names are kept": test.#TraitRender & _lb & {
	parameter: ports: [{port: 443, name: "https"}, {port: 53, protocol: "UDP"}]
	expect: outputs: service: spec: ports: [
		{name: "https", port: 443, targetPort: 443, protocol: "TCP"},
		{name: "udp-53", port: 53, targetPort: 53, protocol: "UDP"},
	] @exact()
}

"pool, fixed addresses and a shared IP as MetalLB's annotations": test.#TraitRender & _lb & {
	parameter: {ports: [{port: 80}], pool: "lb-pools", ips: ["10.98.0.200"], sharedIP: "shop"}
	expect: outputs: service: metadata: annotations: {
		"metallb.io/address-pool":    "lb-pools"
		"metallb.io/loadBalancerIPs": "10.98.0.200"
		"metallb.io/allow-shared-ip": "shop"
	} @exact()
}

"two fixed addresses, one per family": test.#TraitRender & _lb & {
	parameter: {ports: [{port: 80}], ips: ["10.98.0.200", "fd00:10:98::200"]}
	expect: outputs: service: metadata: annotations: "metallb.io/loadBalancerIPs": "10.98.0.200,fd00:10:98::200"
}

"loadBalancerClass, for a MetalLB beside another load balancer": test.#TraitRender & _lb & {
	parameter: {ports: [{port: 80}], loadBalancerClass: "metallb.io/metallb"}
	expect: outputs: service: spec: loadBalancerClass: "metallb.io/metallb"
}

"externalTrafficPolicy Local keeps the client's address": test.#TraitRender & _lb & {
	parameter: {ports: [{port: 80}], externalTrafficPolicy: "Local"}
	expect: outputs: service: spec: externalTrafficPolicy: "Local"
}

"serviceName and selector for a workload whose pods carry other labels": test.#TraitRender & _lb & {
	parameter: {ports: [{port: 80}], serviceName: "shop-public", selector: app: "shop"}
	expect: outputs: service: {
		metadata: name: "shop-public"
		spec: selector: {app: "shop"} @exact()
	}
}

"refuses no ports": test.#TraitRender & _lb & {
	parameter: ports: []
	expect: error: =~"ports"
}

"refuses a port listed twice": test.#TraitRender & _lb & {
	parameter: ports: [{port: 80}, {port: 80, targetPort: 8080}]
	expect: error: =~"port 80/TCP is listed twice"
}

"refuses a fixed address that isn't an IP": test.#TraitRender & _lb & {
	parameter: {ports: [{port: 80}], ips: ["shop.example.com"]}
	expect: error: =~"ips: shop\\.example\\.com is not an IP address"
}

"refuses two fixed addresses of one family": test.#TraitRender & _lb & {
	parameter: {ports: [{port: 80}], ips: ["10.98.0.200", "10.98.0.201"]}
	expect: error: =~"ips takes one address per family"
}

_svc: {
	_annotations: {...}
	_ingress: [...{...}]
	out: service: {
		metadata: annotations: _annotations
		status: loadBalancer: ingress: _ingress
	}
}

"waiting for an address": test.#TraitStatus & _lb & {
	parameter: {ports: [{port: 80}], pool: "lb-pools"}
	expect: {
		healthy: false
		message: "Waiting for an address: no pool matches, or every pool is full. kubectl describe service shop-lb -n shop shows MetalLB's events"
		details: {service: "shop-lb", pool: "lb-pools", ports: "80"}
	}
}

"reachable at MetalLB's address": test.#TraitStatus & _lb & {
	parameter: ports: [{port: 80}, {port: 443}]
	observed: outputs: (_svc & {_annotations: "metallb.io/ip-allocated-from-pool": "lb-pools", _ingress: [{ip: "10.98.0.200", ipMode: "VIP"}]}).out
	expect: {
		healthy: true
		message: "Reachable at 10.98.0.200 on 80, 443 (pool lb-pools)"
		details: {service: "shop-lb", ip: "10.98.0.200", pool: "lb-pools", ports: "80,443"}
	}
}

"names an address another load balancer gave": test.#TraitStatus & _lb & {
	parameter: ports: [{port: 80}]
	observed: outputs: (_svc & {_annotations: {}, _ingress: [{ip: "172.18.0.2", ipMode: "VIP"}]}).out
	expect: {
		healthy: true
		message: "Reachable at 172.18.0.2 on 80, given by another load balancer, not MetalLB: set loadBalancerClass here and on the addon to have MetalLB serve it"
		details: {ip: "172.18.0.2", pool: ""}
	}
}

"both families listed": test.#TraitStatus & _lb & {
	parameter: ports: [{port: 80}]
	observed: outputs: (_svc & {_annotations: "metallb.io/ip-allocated-from-pool": "dual", _ingress: [{ip: "10.98.0.200"}, {ip: "fd00:10:98::200"}]}).out
	expect: message: "Reachable at 10.98.0.200, fd00:10:98::200 on 80 (pool dual)"
}
