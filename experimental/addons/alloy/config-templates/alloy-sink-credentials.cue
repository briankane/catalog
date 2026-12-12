metadata: {
	name:        "alloy-sink-credentials"
	alias:       "Alloy Sink Credentials"
	description: "The credentials the alloy addon's sinks sign in with, by key. Name the Config alloy-sink-credentials and distribute it to the alloy namespace of each cluster the addon runs on."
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
		// +usage=Each credential by the key a sink's auth reads: loki-username and loki-password, or loki-token, and the same for traces, profiles and metrics
		// +ui:label=Credentials
		// +ui:type=Password
		credentials: [=~"^(loki|traces|profiles|metrics)-(username|password|token)$"]: string
	}
}
