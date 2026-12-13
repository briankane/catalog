authentication: {
	type:        "component"
	description: "Asks for a user and password, or an API key, before a route's requests reach the app, as ingress-nginx's auth-type and auth-secret did: an NGINX Gateway Fabric AuthenticationFilter, which an http-route rule names in extensionRefs."
	attributes: {
		workload: {
			definition: {
				apiVersion: "gateway.nginx.org/v1alpha1"
				kind:       "AuthenticationFilter"
			}
			type: "authenticationfilters.gateway.nginx.org"
		}
		status: {
			healthPolicy: #"""
				_controllers: *context.output.status.controllers | []
				_bad: [for x in _controllers for c in *x.conditions | [] if c.type == "Accepted" && c.status == "False" {c}]
				isHealth: len(_bad) == 0
				"""#
			customStatus: #"""
				_controllers: *context.output.status.controllers | []
				_bad: [for x in _controllers for c in *x.conditions | [] if c.type == "Accepted" && c.status == "False" {
					[if c.message != _|_ if c.message != "" {"\(c.type): \(c.message)"}, "\(c.type): \(c.reason)"][0]
				}]
				_ok: [for x in _controllers for c in *x.conditions | [] if c.type == "Accepted" && c.status == "True" {c}]
				_use: "Refer to it from an http-route rule: extensionRefs: [{group: gateway.nginx.org, kind: AuthenticationFilter, name: \(context.output.metadata.name)}]"
				message: [
					for m in _bad {m},
					if len(_ok) > 0 {"Accepted. \(_use)"},
					_use,
				][0]
				"""#
			details: #"""
				type: context.output.spec.type
				if context.output.spec.basic != _|_ {secret: context.output.spec.basic.secretRef.name}
				if context.output.spec.apiKey != _|_ {secret: context.output.spec.apiKey.secretRef.name}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "gateway.nginx.org/v1alpha1"
		kind:       "AuthenticationFilter"
		metadata: name: context.name
		spec: {
			if parameter.basic != _|_ if parameter.apiKey == _|_ {
				type: "Basic"
				basic: {
					secretRef: name: parameter.basic.secret
					realm: parameter.basic.realm
				}
			}
			if parameter.apiKey != _|_ if parameter.basic == _|_ {
				type: "APIKey"
				apiKey: {
					secretRef: name: parameter.apiKey.secret
					sources: [for s in parameter.apiKey.sources {type: s.type, name: s.name}]
				}
			}
		}
	}

	errs: [
		if parameter.basic == _|_ if parameter.apiKey == _|_ {"give basic or apiKey: the kind of authentication, and the Secret it reads"},
		if parameter.basic != _|_ if parameter.apiKey != _|_ {"give basic or apiKey, not both: a filter does one kind; name two filters in the rule's extensionRefs for both"},
		if parameter.basic != _|_ if parameter.basic.secret == _|_ {"basic needs secret: a Secret in the component's namespace whose auth key holds htpasswd lines"},
		if parameter.apiKey != _|_ if parameter.apiKey.secret == _|_ {"apiKey needs secret: a Secret in the component's namespace whose auth key holds client:key lines"},
		if parameter.apiKey != _|_ if len(parameter.apiKey.sources) > 2 {"apiKey takes one or two sources: a header, a query parameter, or one of each"},
	]

	parameter: {
		// +usage=HTTP basic authentication, as ingress-nginx's auth-type: basic: a user and password from an htpasswd Secret
		// +ui:label=Basic
		basic?: {
			// +usage=Secret in the component's namespace whose auth key holds htpasswd lines, one user each, as ingress-nginx's auth-secret: kubectl create secret generic shop-users --from-file=auth=htpasswd
			// +ui:label=Secret
			// +ui:placeholder=shop-users
			secret?: string
			// +usage=Realm browsers show when they ask for the user and password
			// +ui:label=Realm
			realm: *"Restricted" | string
		}
		// +usage=API key authentication: a key in a request header or query parameter, checked against a Secret
		// +ui:label=API Key
		apiKey?: {
			// +usage=Secret in the component's namespace whose auth key holds one client-name:api-key pair per line
			// +ui:label=Secret
			// +ui:placeholder=shop-keys
			secret?: string
			// +usage=Where requests carry the key: a header, a query parameter, or one of each. Default: the X-API-Key header
			// +ui:label=Sources
			// +ui:itemLabel=name
			sources: *[{type: "Header", name: "X-API-Key"}] | [...{
				// +usage=Header or Query
				// +ui:label=Type
				type: *"Header" | "Query"
				// +usage=Header or query parameter name, such as X-API-Key or api_key
				// +ui:label=Name
				// +ui:placeholder=X-API-Key
				name: =~"^[A-Za-z0-9_-]+$"
			}]
		}
	}
}
