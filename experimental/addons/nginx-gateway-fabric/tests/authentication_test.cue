import "vela/test"

_auth: {
	definition: "nginx/v1alpha1/authentication"
	context: {name: "shop-auth", namespace: "shop"}
}

"basic auth from an htpasswd Secret, named by the component": test.#ComponentRender & _auth & {
	parameter: basic: secret: "shop-users"
	expect: output: {
		apiVersion: "gateway.nginx.org/v1alpha1"
		kind:       "AuthenticationFilter"
		metadata: name: "shop-auth"
		spec: {
			type: "Basic"
			basic: {secretRef: name: "shop-users", realm: "Restricted"} @exact()
			apiKey?: _|_
		}
	}
}

"a realm of its own": test.#ComponentRender & _auth & {
	parameter: basic: {secret: "shop-users", realm: "Shop staff"}
	expect: output: spec: basic: realm: "Shop staff"
}

"API keys from a header, the default, and a query parameter": test.#ComponentRender & _auth & {
	parameter: apiKey: {secret: "shop-keys", sources: [{name: "X-API-Key"}, {type: "Query", name: "api_key"}]}
	expect: output: spec: {
		type: "APIKey"
		apiKey: {
			secretRef: name: "shop-keys"
			sources: [{type: "Header", name: "X-API-Key"}, {type: "Query", name: "api_key"}] @exact()
		}
		basic?: _|_
	}
}

"API keys read X-API-Key when no source is given": test.#ComponentRender & _auth & {
	parameter: apiKey: secret: "shop-keys"
	expect: output: spec: apiKey: sources: [{type: "Header", name: "X-API-Key"}] @exact()
}

"refuses neither kind": test.#ComponentRender & _auth & {
	parameter: {}
	expect: error: =~"give basic or apiKey"
}

"refuses both kinds": test.#ComponentRender & _auth & {
	parameter: {basic: secret: "u", apiKey: secret: "k"}
	expect: error: =~"give basic or apiKey, not both"
}

"refuses a kind with no Secret": test.#ComponentRender & _auth & {
	parameter: basic: realm: "Shop"
	expect: error:    =~"basic needs secret"
}

"refuses more than two key sources": test.#ComponentRender & _auth & {
	parameter: apiKey: {secret: "k", sources: [{name: "a"}, {name: "b"}, {name: "c"}]}
	expect: error: =~"apiKey takes one or two sources"
}

"healthy before NGINX Gateway Fabric reports, saying how to use it": test.#ComponentStatus & _auth & {
	parameter: basic: secret: "shop-users"
	observed: output: status: {}
	expect: {
		healthy: true
		message: "Refer to it from an http-route rule: extensionRefs: [{group: gateway.nginx.org, kind: AuthenticationFilter, name: shop-auth}]"
		details: {type: "Basic", secret: "shop-users"}
	}
}

"healthy once accepted": test.#ComponentStatus & _auth & {
	parameter: apiKey: secret: "shop-keys"
	observed: output: status: controllers: [{controllerName: "gateway.nginx.org/nginx-gateway-controller", conditions: [{type: "Accepted", status: "True", reason: "Accepted", message: "The AuthenticationFilter is accepted"}]}]
	expect: {healthy: true, message: =~"^Accepted\\. Refer to it from an http-route rule", details: {type: "APIKey", secret: "shop-keys"}}
}

"refused by NGINX Gateway Fabric is unhealthy, with its message": test.#ComponentStatus & _auth & {
	parameter: basic: secret: "shop-users"
	observed: output: status: controllers: [{controllerName: "gateway.nginx.org/nginx-gateway-controller", conditions: [{type: "Accepted", status: "False", reason: "Invalid", message: "Secret shop/shop-users does not exist"}]}]
	expect: {healthy: false, message: "Accepted: Secret shop/shop-users does not exist"}
}
