federation: {
	type:        "component"
	alias:       "SPIFFE Federation"
	description: "Trusts another SPIFFE trust domain: the SPIRE server fetches that domain's public trust bundle from its bundle endpoint and keeps it current, so workloads whose spiffe-id federates with it can verify its workloads. Only public bundles cross; for platform Applications in vela-system."
	attributes: {
		workload: {
			definition: {
				apiVersion: "spire.spiffe.io/v1alpha1"
				kind:       "ClusterFederatedTrustDomain"
			}
			type: "clusterfederatedtrustdomains.spire.spiffe.io"
		}
		// A ClusterFederatedTrustDomain has no status, so the message says what the server was told.
		status: {
			customStatus: #"""
				message: "Federated with \(parameter.trustDomain) through \(parameter.bundleEndpointURL)"
				"""#
			details: #"""
				trustDomain: parameter.trustDomain
				bundleEndpointURL: parameter.bundleEndpointURL
				profile: [if parameter.profile.httpsWeb != _|_ {"https_web"}, "https_spiffe"][0]
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "spire.spiffe.io/v1alpha1"
		kind:       "ClusterFederatedTrustDomain"
		metadata: name: context.name
		spec: {
			className:         "spire-mgmt-spire"
			trustDomain:       parameter.trustDomain
			bundleEndpointURL: parameter.bundleEndpointURL
			if parameter.profile.httpsSpiffe != _|_ {
				bundleEndpointProfile: {type: "https_spiffe", endpointSPIFFEID: parameter.profile.httpsSpiffe.endpointSPIFFEID}
			}
			if parameter.profile.httpsWeb != _|_ {
				bundleEndpointProfile: type: "https_web"
			}
			if parameter.bundle != _|_ {trustDomainBundle: parameter.bundle}
		}
	}

	errs: [
		if context.appNamespace != "vela-system" {
			"federation writes a ClusterFederatedTrustDomain, which every workload in the cluster may come to trust: only Applications in vela-system may use it"
		},
		if parameter.profile.httpsSpiffe != _|_ if !(parameter.profile.httpsSpiffe.endpointSPIFFEID =~ "^spiffe://\(parameter.trustDomain)/") {
			"profile.httpsSpiffe.endpointSPIFFEID \(parameter.profile.httpsSpiffe.endpointSPIFFEID) is not in \(parameter.trustDomain): the bundle endpoint is the other trust domain's server, such as spiffe://\(parameter.trustDomain)/spire/server"
		},
	]

	parameter: {
		// +usage=The trust domain to trust, such as partner.example.com
		// +ui:label=Trust Domain
		// +ui:placeholder=partner.example.com
		trustDomain: =~"^[a-z0-9]([-a-z0-9_]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9_]*[a-z0-9])?)*$"
		// +usage=Its bundle endpoint, over https, such as https://spire-bundle.partner.example.com:8443
		// +ui:label=Bundle Endpoint URL
		// +ui:placeholder=https://spire-bundle.partner.example.com:8443
		bundleEndpointURL: =~"^https://[^\\s/]+(/[^\\s]*)?$"
		// +usage=How the server checks the bundle endpoint: httpsSpiffe, by the endpoint's own SPIFFE ID (SPIRE's bundle endpoint, the default); httpsWeb, by a web PKI certificate, as behind an Ingress
		// +ui:label=Profile
		// +ui:oneOf
		profile: close({
			// +usage=The endpoint proves its SPIFFE ID in the other trust domain
			// +ui:label=SPIFFE Authentication
			httpsSpiffe: {
				// +usage=The endpoint's SPIFFE ID, the other trust domain's server: spiffe://partner.example.com/spire/server
				// +ui:label=Endpoint SPIFFE ID
				// +ui:placeholder=spiffe://partner.example.com/spire/server
				endpointSPIFFEID: =~"^spiffe://[a-z0-9._-]+(/[-._~a-zA-Z0-9]+)+$"
			}
		}) | close({
			// +usage=The endpoint has a certificate from a public or corporate CA the server trusts
			// +ui:label=Web PKI
			httpsWeb: {}
		})
		// +usage=The other trust domain's bundle to start from, in SPIFFE bundle (JWKS) format, as spire-server bundle show -format spiffe prints it. httpsSpiffe needs it to check the endpoint the first time; after that the server keeps it current itself. It is public: no keys but public ones
		// +ui:label=Initial Bundle
		// +ui:type=TextArea
		bundle?: =~"^\\s*\\{"
	}
}
