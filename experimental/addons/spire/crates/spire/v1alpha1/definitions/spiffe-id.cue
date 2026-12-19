"spiffe-id": {
	type:        "component"
	alias:       "SPIFFE ID"
	description: "A named SPIFFE identity, spiffe://trust-domain/path, for the pods in the namespaces given that a workload-api trait marks with its identity or that carry its pod labels. A ClusterSPIFFEID is cluster-wide and can name any workload, so this is for platform Applications in vela-system."
	attributes: {
		workload: {
			definition: {
				apiVersion: "spire.spiffe.io/v1alpha1"
				kind:       "ClusterSPIFFEID"
			}
			type: "clusterspiffeids.spire.spiffe.io"
		}
		status: {
			healthPolicy: #"""
				$s: *context.output.status.stats | {}
				isHealth: (*$s.entryFailures | 0) == 0 && (*$s.podEntryRenderFailures | 0) == 0 && context.output.status != _|_
				"""#
			customStatus: #"""
				$s: *context.output.status.stats | {}
				$pods: *$s.podsSelected | 0
				$set: *$s.entriesToSet | 0
				$failed: *$s.entryFailures | 0
				$render: *$s.podEntryRenderFailures | 0
				$masked: *$s.entriesMasked | 0
				message: [
					if context.output.status == _|_ {"Waiting for SPIRE's controller-manager to reconcile it"},
					if $render > 0 {"\($render) pods' entries couldn't be rendered from the template: kubectl -n spire-server logs statefulset/spire-server -c spire-controller-manager"},
					if $failed > 0 {"\($failed) of \($set) entries failed to write to the SPIRE server: kubectl -n spire-server logs statefulset/spire-server -c spire-controller-manager"},
					if $masked > 0 {"\($pods) pods selected, \($set) entries; \($masked) masked by another ClusterSPIFFEID that names the same pods"},
					"\($pods) pods selected, \($set) entries",
				][0]
				"""#
			details: #"""
				$s: *context.output.status.stats | {}
				podsSelected: *$s.podsSelected | 0
				entriesToSet: *$s.entriesToSet | 0
				entriesMasked: *$s.entriesMasked | 0
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "spire.spiffe.io/v1alpha1"
		kind:       "ClusterSPIFFEID"
		metadata: name: context.name
		spec: {
			// The class of the addon's controller-manager, which reconciles only its own.
			className: "spire-mgmt-spire"
			// The trust domain is the server's: the path is all a component chooses.
			spiffeIDTemplate: "spiffe://{{ .TrustDomain }}\(parameter.path)"
			namespaceSelector: matchExpressions: [{key: "kubernetes.io/metadata.name", operator: "In", values: parameter.namespaces}]
			podSelector: matchLabels: {
				if parameter.identity != _|_ {"spire.oam.dev/identity": parameter.identity}
				if parameter.podLabels != _|_ {parameter.podLabels}
			}
			if parameter.dnsNames != _|_ {dnsNameTemplates: parameter.dnsNames}
			if parameter.federatesWith != _|_ {federatesWith: parameter.federatesWith}
			if parameter.ttl != _|_ {ttl: parameter.ttl}
			if parameter.jwtTtl != _|_ {jwtTtl: parameter.jwtTtl}
		}
	}

	errs: [
		if context.appNamespace != "vela-system" {
			"spiffe-id writes a ClusterSPIFFEID, which can give any pod in the cluster any identity: only Applications in vela-system may use it. Ask the platform team for one, or use the workload-api trait for your pods' own namespace and ServiceAccount identity"
		},
		if parameter.identity == _|_ && parameter.podLabels == _|_ {
			"spiffe-id needs identity or podLabels to say which pods it names: without either it would name every pod in its namespaces"
		},
	]

	parameter: {
		// +usage=The identity's path under the trust domain, such as /payments/api for spiffe://trust-domain/payments/api
		// +ui:label=Path
		// +ui:placeholder=/payments/api
		path: =~"^(/[-._~a-zA-Z0-9]+)+$" & !~"/\\.\\.?(/|$)"
		// +usage=The namespaces whose pods it may name
		// +ui:label=Namespaces
		namespaces: [=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$", ...=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"]
		// +usage=The pods' identity, as a workload-api trait's identity names it
		// +ui:label=Identity
		// +ui:placeholder=payments-api
		identity?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$" & =~"^.{1,63}$"
		// +usage=Pod labels the pods must carry as well, or instead of identity
		// +ui:label=Pod Labels
		podLabels?: [string]: string
		// +usage=DNS names for the X.509-SVID, such as api.payments.svc
		// +ui:label=DNS Names
		// +ui:placeholder=api.payments.svc
		dnsNames?: [...=~"^[a-z0-9*]([-a-z0-9.]*[a-z0-9])?$"]
		// +usage=Other trust domains the pods trust, each joined by a federation component, so they get those trust domains' bundles too
		// +ui:label=Federates With
		// +ui:placeholder=partner.example.com
		federatesWith?: [...=~"^[a-z0-9]([-a-z0-9_]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9_]*[a-z0-9])?)*$"]
		// +usage=The X.509-SVID's lifetime, as a duration such as 1h. Default: the server's
		// +ui:advanced
		// +ui:label=X.509-SVID Lifetime
		// +ui:type=Duration
		ttl?: =~"^([0-9]+(h|m|s))+$"
		// +usage=The JWT-SVID's lifetime, as a duration such as 5m. Default: the server's
		// +ui:advanced
		// +ui:label=JWT-SVID Lifetime
		// +ui:type=Duration
		jwtTtl?: =~"^([0-9]+(h|m|s))+$"
	}
}
