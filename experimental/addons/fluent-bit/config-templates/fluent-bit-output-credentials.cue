metadata: {
	name:        "fluent-bit-output-credentials"
	alias:       "Fluent Bit Output Credentials"
	description: "The credentials the fluent-bit addon's platform outputs read, by key. Name the Config fluent-bit-output-credentials and distribute it to the fluent namespace of each cluster the addon runs on."
	sensitive:   true
	scope:       "system"
}

template: {
	output: {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		type:       "Opaque"
		stringData: parameter.credentials
	}

	parameter: {
		// +usage=Each credential by the key an output's credentials name, such as loki-password
		// +ui:label=Credentials
		credentials: [=~"^[-._a-zA-Z0-9]+$"]: string
	}
}
