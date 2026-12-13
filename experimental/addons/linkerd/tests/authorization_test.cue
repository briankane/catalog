import "vela/test"

_authz: {
	definition: "linkerd/v1alpha1/authorization"
	context: {name: "api", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "api", spec: template: spec: containers: [{name: "api", image: "api"}]}
}

// The Server every entry makes: the component's pods, on that port, denying what no authorization lets in.
_server: {
	_port:     int | string
	_protocol: *"unknown" | string
	out: {
		apiVersion: "policy.linkerd.io/v1beta3"
		kind:       "Server"
		metadata: {name: "api-\(_port)", namespace: "shop"}
		spec: {
			podSelector: {matchLabels: {"app.oam.dev/component": "api"} @exact()} @exact()
			port:          _port
			proxyProtocol: _protocol
			accessPolicy:  "deny"
		} @exact()
	}
}

"service accounts from this and another namespace, on a port by number": test.#TraitRender & _authz & {
	parameter: ports: [{port: 8080, allow: serviceAccounts: [{name: "web"}, {name: "checkout", namespace: "orders"}]}]
	expect: outputs: {
		"server-8080": (_server & {_port: 8080}).out
		"identities-8080": {
			apiVersion: "policy.linkerd.io/v1alpha1"
			kind:       "MeshTLSAuthentication"
			metadata: {name: "api-8080-identities", namespace: "shop"}
			spec: {identityRefs: [
				{kind: "ServiceAccount", name: "web", namespace: "shop"},
				{kind: "ServiceAccount", name: "checkout", namespace: "orders"},
			] @exact()} @exact()
		}
		"allow-identities-8080": {
			apiVersion: "policy.linkerd.io/v1alpha1"
			kind:       "AuthorizationPolicy"
			metadata: {name: "api-8080-identities", namespace: "shop"}
			spec: {
				targetRef: {group: "policy.linkerd.io", kind: "Server", name: "api-8080"} @exact()
				requiredAuthenticationRefs: [{group: "policy.linkerd.io", kind: "MeshTLSAuthentication", name: "api-8080-identities"}] @exact()
			} @exact()
		}
		"networks-8080"?:       _|_
		"allow-networks-8080"?: _|_
		"rate-limit-8080"?:     _|_
	}
}

"whole namespaces, by name": test.#TraitRender & _authz & {
	parameter: ports: [{port: "http", protocol: "HTTP/1", allow: namespaces: ["ops", "shop"]}]
	expect: outputs: {
		"server-http": (_server & {_port: "http", _protocol: "HTTP/1"}).out
		"identities-http": spec: identityRefs: [{kind: "Namespace", name: "ops"}, {kind: "Namespace", name: "shop"}] @exact()
	}
}

"networks are a policy of their own, so either a meshed caller or one from the network gets in": test.#TraitRender & _authz & {
	parameter: ports: [{port: 9090, allow: {serviceAccounts: [{name: "prometheus", namespace: "monitoring"}], networks: ["10.0.0.0/8"]}}]
	expect: outputs: {
		"networks-9090": {
			apiVersion: "policy.linkerd.io/v1alpha1"
			kind:       "NetworkAuthentication"
			metadata: {name: "api-9090-networks", namespace: "shop"}
			spec: {networks: [{cidr: "10.0.0.0/8"}] @exact()} @exact()
		}
		"allow-networks-9090": spec: requiredAuthenticationRefs: [{group: "policy.linkerd.io", kind: "NetworkAuthentication", name: "api-9090-networks"}] @exact()
		"allow-identities-9090": spec: requiredAuthenticationRefs: [{group: "policy.linkerd.io", kind: "MeshTLSAuthentication", name: "api-9090-identities"}] @exact()
	}
}

"deny makes the Server alone, so nothing gets in": test.#TraitRender & _authz & {
	parameter: ports: [{port: 8443, protocol: "TLS", deny: true}]
	expect: outputs: {
		"server-8443": (_server & {_port: 8443, _protocol: "TLS"}).out
		"allow-identities-8443"?: _|_
		"identities-8443"?:       _|_
		"allow-networks-8443"?:   _|_
	}
}

"a rate limit on the Server, in total and per caller": test.#TraitRender & _authz & {
	parameter: ports: [{port: 8080, protocol: "HTTP/2", allow: namespaces: ["shop"], rateLimit: {total: 100, perIdentity: 10}}]
	expect: outputs: "rate-limit-8080": {
		apiVersion: "policy.linkerd.io/v1alpha1"
		kind:       "HTTPLocalRateLimitPolicy"
		metadata: {name: "api-8080", namespace: "shop"}
		spec: {
			targetRef: {group: "policy.linkerd.io", kind: "Server", name: "api-8080"} @exact()
			total: {requestsPerSecond: 100} @exact()
			identity: {requestsPerSecond: 10} @exact()
		} @exact()
	}
}

"several ports, each its own Server": test.#TraitRender & _authz & {
	parameter: ports: [{port: 8080, allow: namespaces: ["shop"]}, {port: 9090, deny: true}]
	expect: outputs: {
		"server-8080": spec: port: 8080
		"server-9090": spec: port: 9090
	}
}

"an entry with neither allow nor deny is refused, as an empty allow-list denies every caller": test.#TraitRender & _authz & {
	parameter: ports: [{port: 8080}]
	expect: error: =~"port 8080 says neither who may call it nor deny: true. An empty allow-list denies every caller: list them under allow, or set deny to mean it"
}

"an empty allow is refused the same way": test.#TraitRender & _authz & {
	parameter: ports: [{port: 8080, allow: {}}]
	expect: error: =~"port 8080 says neither who may call it nor deny: true"
}

"allow beside deny is refused": test.#TraitRender & _authz & {
	parameter: ports: [{port: 8080, deny: true, allow: namespaces: ["shop"]}]
	expect: error: =~"port 8080 has both allow and deny: true, and deny refuses every caller: drop one"
}

"a port listed twice is refused": test.#TraitRender & _authz & {
	parameter: ports: [{port: 8080, deny: true}, {port: 8080, allow: namespaces: ["shop"]}]
	expect: error: =~"port 8080 is listed twice: one entry per port"
}

"a rate limit on traffic that isn't HTTP is refused": test.#TraitRender & _authz & {
	parameter: ports: [{port: 5432, protocol: "opaque", allow: namespaces: ["shop"], rateLimit: total: 10}]
	expect: error: =~"port 5432 limits requests, and its protocol is opaque: a rate limit counts HTTP requests, so set protocol to HTTP/1, HTTP/2, gRPC or unknown"
}

"a rate limit with no limit in it is refused": test.#TraitRender & _authz & {
	parameter: ports: [{port: 8080, allow: namespaces: ["shop"], rateLimit: {}}]
	expect: error: =~"port 8080's rateLimit sets no limit: give total, perIdentity or both"
}

"no ports is refused": test.#TraitRender & _authz & {
	parameter: ports: []
	expect: error: =~"ports is empty: give each port to authorize"
}

_authzStatus: {
	definition: "fixtures/deployment"
	context: {name: "api", namespace: "shop"}
	parameter: image: "api:1.0"
	_trait: {...}
	traits: [{definition: "linkerd/v1alpha1/authorization", parameter: _trait}]
}

"says who may call each port": test.#ComponentStatus & _authzStatus & {
	_trait: ports: [
		{port: "http", allow: {serviceAccounts: [{name: "web"}, {name: "checkout", namespace: "orders"}], namespaces: ["ops"], networks: ["10.0.0.0/8"]}},
		{port: 9090, deny: true},
	]
	expect: traits: "linkerd-v1alpha1-authorization": {
		healthy: true
		message: "Port http: service accounts web, checkout (orders), namespace ops and network 10.0.0.0/8 may call it. Port 9090: no caller"
		details: ports: "http, 9090"
	}
}

"an accepted rate limit is healthy and says so": test.#ComponentStatus & _authzStatus & {
	_trait: ports: [{port: 8080, allow: serviceAccounts: [{name: "web"}], rateLimit: total: 50}]
	observed: traits: "linkerd-v1alpha1-authorization": outputs: "rate-limit-8080": status: conditions: [{type: "Accepted", status: "True", reason: "Accepted"}]
	expect: traits: "linkerd-v1alpha1-authorization": {healthy: true, message: "Port 8080: service account web may call it, at most 50 requests a second"}
}

"a refused rate limit is unhealthy, with Linkerd's reason": test.#ComponentStatus & _authzStatus & {
	_trait: ports: [{port: 8080, allow: serviceAccounts: [{name: "web"}], rateLimit: perIdentity: 5}]
	observed: traits: "linkerd-v1alpha1-authorization": outputs: "rate-limit-8080": status: conditions: [{type: "Accepted", status: "False", reason: "RateLimitReasonAlreadyExists", message: "A RateLimit policy already exists for this server"}]
	expect: traits: "linkerd-v1alpha1-authorization": {healthy: false, message: "Port 8080's rate limit is not accepted: RateLimitReasonAlreadyExists, A RateLimit policy already exists for this server"}
}
