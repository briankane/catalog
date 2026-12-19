import "vela/test"

_s: {
	definition: "spire/v1alpha1/spiffe-id"
	context: {name: "payments-api", appName: "identities", namespace: *"vela-system" | string, appNamespace: *"vela-system" | string}
	parameter: {path: *"/payments/api" | string, namespaces: *["payments"] | _, identity: "payments-api"}
}

"a ClusterSPIFFEID of the addon's class, under the server's trust domain, for the pods marked with its identity": test.#ComponentRender & _s & {
	expect: output: {
		apiVersion: "spire.spiffe.io/v1alpha1"
		kind:       "ClusterSPIFFEID"
		metadata: name: "payments-api"
		spec: {
			className:        "spire-mgmt-spire"
			spiffeIDTemplate: "spiffe://{{ .TrustDomain }}/payments/api"
			namespaceSelector: matchExpressions: [{key: "kubernetes.io/metadata.name", operator: "In", values: ["payments"]}]
			podSelector: matchLabels: {"spire.oam.dev/identity": "payments-api"} @exact()
		} @exact()
	}
}

"pod labels, DNS names, federation and lifetimes": test.#ComponentRender & _s & {
	parameter: {podLabels: tier: "api", dnsNames: ["api.payments.svc"], federatesWith: ["partner.example.com"], ttl: "1h", jwtTtl: "5m"}
	expect: output: spec: {
		podSelector: matchLabels: {"spire.oam.dev/identity": "payments-api", tier: "api"} @exact()
		dnsNameTemplates: ["api.payments.svc"]
		federatesWith: ["partner.example.com"]
		ttl:    "1h"
		jwtTtl: "5m"
		admin?:      _|_
		downstream?: _|_
	}
}

"pod labels alone": test.#ComponentRender & {
	definition: "spire/v1alpha1/spiffe-id"
	context: _s.context
	parameter: {path: "/billing", namespaces: ["billing"], podLabels: app: "billing"}
	expect: output: spec: podSelector: matchLabels: {app: "billing"} @exact()
}

"refuses an Application outside vela-system": test.#ComponentRender & _s & {
	context: {namespace: "payments", appNamespace: "payments"}
	expect: error: =~"only Applications in vela-system may use it"
}

"refuses one that would name every pod in its namespaces": test.#ComponentRender & {
	definition: "spire/v1alpha1/spiffe-id"
	context: {name: "all", appName: "identities", namespace: *"vela-system" | string, appNamespace: *"vela-system" | string}
	parameter: {path: "/all", namespaces: ["payments"]}
	expect: error: =~"spiffe-id needs identity or podLabels"
}

"refuses a whole SPIFFE ID in place of a path": test.#ComponentRender & _s & {
	parameter: path: "spiffe://other.example.com/payments"
	expect: error: =~"spiffe://other.example.com/payments"
}

"refuses a path that climbs out with dot segments": test.#ComponentRender & _s & {
	parameter: path: "/payments/../admin"
	expect: error: =~"payments/../admin"
}

"refuses a templated path": test.#ComponentRender & _s & {
	parameter: path: "/{{ .PodMeta.Name }}"
	expect: error: =~"PodMeta"
}

"refuses no namespaces": test.#ComponentRender & _s & {
	parameter: namespaces: []
	expect: error: _
}

"healthy once the controller-manager has set every entry": test.#ComponentStatus & _s & {
	observed: output: status: stats: {namespacesSelected: 1, podsSelected: 2, entriesToSet: 2, entryFailures: 0, podEntryRenderFailures: 0, entriesMasked: 0}
	expect: {
		healthy: true
		message: "2 pods selected, 2 entries"
		// Details reach the status as strings.
		details: {podsSelected: "2", entriesToSet: "2", entriesMasked: "0"} @exact()
	}
}

"a masked entry is a warning in the message": test.#ComponentStatus & _s & {
	observed: output: status: stats: {podsSelected: 2, entriesToSet: 2, entriesMasked: 1}
	expect: {healthy: true, message: "2 pods selected, 2 entries; 1 masked by another ClusterSPIFFEID that names the same pods"}
}

"unhealthy when an entry fails": test.#ComponentStatus & _s & {
	observed: output: status: stats: {podsSelected: 3, entriesToSet: 3, entryFailures: 1}
	expect: {healthy: false, message: =~"^1 of 3 entries failed to write to the SPIRE server"}
}

"unhealthy when a pod's entry can't be rendered": test.#ComponentStatus & _s & {
	observed: output: status: stats: {podsSelected: 1, podEntryRenderFailures: 1}
	expect: {healthy: false, message: =~"^1 pods' entries couldn't be rendered"}
}

"waiting until reconciled": test.#ComponentStatus & _s & {
	observed: output: {}
	expect: {healthy: false, message: "Waiting for SPIRE's controller-manager to reconcile it"}
}
