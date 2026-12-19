import "vela/test"

_f: {
	definition: "spire/v1alpha1/federation"
	context: {name: "partner", appName: "identities", namespace: *"vela-system" | string, appNamespace: *"vela-system" | string}
	parameter: {
		trustDomain:       *"partner.example.com" | string
		bundleEndpointURL: *"https://spire-bundle.partner.example.com:8443" | string
		profile: *{httpsSpiffe: endpointSPIFFEID: "spiffe://partner.example.com/spire/server"} | _
	}
}

"trusts another trust domain by its bundle endpoint, authenticated by the endpoint's SPIFFE ID": test.#ComponentRender & _f & {
	expect: output: {
		apiVersion: "spire.spiffe.io/v1alpha1"
		kind:       "ClusterFederatedTrustDomain"
		metadata: name: "partner"
		spec: {
			className:         "spire-mgmt-spire"
			trustDomain:       "partner.example.com"
			bundleEndpointURL: "https://spire-bundle.partner.example.com:8443"
			bundleEndpointProfile: {type: "https_spiffe", endpointSPIFFEID: "spiffe://partner.example.com/spire/server"} @exact()
		} @exact()
	}
}

"web PKI, with an initial bundle": test.#ComponentRender & {
	definition: _f.definition
	context: {name: "partner", appName: "identities", namespace: "vela-system", appNamespace: "vela-system"}
	parameter: {trustDomain: "partner.example.com", bundleEndpointURL: "https://spire-bundle.partner.example.com", profile: {httpsWeb: {}}, bundle: "{\"keys\": []}"}
	expect: output: spec: {
		bundleEndpointProfile: {type: "https_web"} @exact()
		trustDomainBundle: "{\"keys\": []}"
	}
}

"refuses a plain http endpoint": test.#ComponentRender & _f & {
	parameter: bundleEndpointURL: "http://spire-bundle.partner.example.com:8443"
	expect: error: =~"http://spire-bundle"
}

"refuses an endpoint ID in another trust domain": test.#ComponentRender & _f & {
	parameter: profile: {httpsSpiffe: endpointSPIFFEID: "spiffe://evil.example.com/spire/server"}
	expect: error: =~"profile.httpsSpiffe.endpointSPIFFEID spiffe://evil.example.com/spire/server is not in partner.example.com"
}

"refuses a bundle that isn't a JWKS document": test.#ComponentRender & _f & {
	parameter: bundle: "-----BEGIN CERTIFICATE-----"
	expect: error: =~"BEGIN CERTIFICATE"
}

"refuses an Application outside vela-system": test.#ComponentRender & _f & {
	context: {namespace: "payments", appNamespace: "payments"}
	expect: error: =~"federation writes a ClusterFederatedTrustDomain"
}

"its status names what the server was told": test.#ComponentStatus & _f & {
	observed: output: {}
	expect: {
		healthy: true
		message: "Federated with partner.example.com through https://spire-bundle.partner.example.com:8443"
		details: {trustDomain: "partner.example.com", bundleEndpointURL: "https://spire-bundle.partner.example.com:8443", profile: "https_spiffe"} @exact()
	}
}
