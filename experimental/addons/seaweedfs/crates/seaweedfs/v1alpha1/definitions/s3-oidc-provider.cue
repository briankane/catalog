import "strings"

"s3-oidc-provider": {
	type:        "component"
	description: "An OIDC issuer a SeaweedFS store trusts, so its tokens can assume s3-role roles."
	attributes: {
		workload: {
			definition: {apiVersion: "seaweed.seaweedfs.com/v1", kind: "S3OIDCProvider"}
			type: "s3oidcproviders.seaweed.seaweedfs.com"
		}
		status: {
			healthPolicy: #"""
				_ready: [if context.output.status != _|_ if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" if c.status == "True" {c}]
				isHealth: len(_ready) > 0
				"""#
			customStatus: #"""
				_ready: [if context.output.status != _|_ if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" {c}]
				// Before the operator sets Ready, the conditions it did set say why.
				_why: [if len(_ready) == 0 if context.output.status != _|_ if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.message != _|_ if c.message != "" {c.message}]
				message: [
					for c in _ready if c.status == "True" {"Ready"},
					for c in _ready if c.message != _|_ if c.message != "" {c.message},
					for c in _ready if c.reason != _|_ {c.reason},
					for m in _why {m},
					"Waiting for the SeaweedFS operator",
				][0]
				"""#
			details: #"""
				issuer: context.output.spec.issuerURL
				if context.output.status != _|_ if context.output.status.providerArn != _|_ {arn: context.output.status.providerArn}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "S3OIDCProvider"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			seaweedRef: {
				name: parameter.cluster.name
				if parameter.cluster.namespace != _|_ {namespace: parameter.cluster.namespace}
			}
			issuerURL: parameter.issuerURL
			clientIDs: parameter.clientIDs
			if parameter.thumbprints != _|_ {thumbprints: parameter.thumbprints}
			reclaimPolicy: parameter.reclaimPolicy
		}
	}

	parameter: {
		// +usage=The store that trusts the issuer: a cluster component's name, and its namespace when it isn't the Application's. A store in another namespace must be shared with this one (its shareWith)
		// +ui:label=Store
		cluster: {
			// +usage=The store's name
			// +ui:label=Name
			name: string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=The store's namespace. Default: the Application's
			// +ui:label=Namespace
			namespace?: string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		}
		// +usage=The issuer's URL, the provider's identity. Can't be changed once set
		// +ui:label=Issuer URL
		// +ui:placeholder=https://oidc.example.org
		issuerURL: string & =~"^https://" & strings.MaxRunes(2048)
		// +usage=The audiences (the aud claim) accepted from the issuer
		// +ui:label=Client IDs
		// +ui:placeholder=seaweedfs-s3
		clientIDs: [...string & =~"."] & [_, ...]
		// +usage=SHA-1 thumbprints of the issuer's CA, 40 hex characters each, where its TLS chain can't be checked another way
		// +ui:advanced
		// +ui:label=Thumbprints
		thumbprints?: [...string & =~"^[A-Fa-f0-9]{40}$"]
		// +usage=Whether removing the component removes the provider from the store (Delete) or leaves it there (Retain)
		// +ui:advanced
		// +ui:label=On Removal
		reclaimPolicy: *"Delete" | "Retain"
	}
}
