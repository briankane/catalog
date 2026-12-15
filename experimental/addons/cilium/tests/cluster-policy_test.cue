import "vela/test"

_cp: {
	definition: "cilium/v1alpha1/cluster-policy"
	context: {name: "restricted-zone", namespace: "platform", appName: "baselines"}
}

// The namespaces every baseline leaves alone unless told otherwise.
_exempt: {key: "k8s:io.kubernetes.pod.namespace", operator: "NotIn", values: ["kube-system", "vela-system"]}

_dns: {
	toEndpoints: [{matchLabels: {"k8s:io.kubernetes.pod.namespace": "kube-system", "k8s:k8s-app": "kube-dns"} @exact()}] @exact()
	toPorts: [{
		ports: [{port: "53", protocol: "ANY"}] @exact()
		rules: {dns: [{matchPattern: "*"}] @exact()} @exact()
	}] @exact()
}

"a zone of labelled namespaces taking traffic only from itself, with DNS": test.#ComponentRender & _cp & {
	parameter: {
		namespaceLabels: policy: "restricted"
		ingress: [{from: namespaceLabels: policy: "restricted"}]
		egress: [{to: namespaceLabels: policy: "restricted"}]
	}
	expect: output: {
		apiVersion: "cilium.io/v2"
		kind:       "CiliumClusterwideNetworkPolicy"
		// The test stamps the Application's namespace on every output; KubeVela drops it for a cluster-scoped kind.
		metadata: name: "restricted-zone"
		spec: {
			endpointSelector: {
				matchLabels: {"k8s:io.cilium.k8s.namespace.labels.policy": "restricted"} @exact()
				matchExpressions: [_exempt] @exact()
			} @exact()
			ingress: [{fromEndpoints: [{matchLabels: {"k8s:io.cilium.k8s.namespace.labels.policy": "restricted"} @exact()}] @exact()}] @exact()
			egress: [
				{toEndpoints: [{matchLabels: {"k8s:io.cilium.k8s.namespace.labels.policy": "restricted"} @exact()}] @exact()},
				_dns,
			] @exact()
		} @exact()
	}
}

"namespaces by name, narrowed to pods by label": test.#ComponentRender & _cp & {
	parameter: {
		namespaces: ["shop", "orders"]
		podLabels: tier: "db"
		ingress: [{from: pods: labels: tier: "api"}]
	}
	expect: output: spec: endpointSelector: {
		matchLabels: {tier: "db"} @exact()
		matchExpressions: [
			{key: "k8s:io.kubernetes.pod.namespace", operator: "In", values: ["shop", "orders"]},
			_exempt,
		] @exact()
	} @exact()
}

"allNamespaces covers every namespace but the exempt ones": test.#ComponentRender & _cp & {
	parameter: {allNamespaces: true, defaultDeny: ingress: true}
	expect: output: spec: {
		endpointSelector: {matchExpressions: [_exempt] @exact()} @exact()
		enableDefaultDeny: {ingress: true} @exact()
		ingress?: _|_
		egress?:  _|_
	}
}

"a list of its own replaces the exemptions": test.#ComponentRender & _cp & {
	parameter: {allNamespaces: true, exemptNamespaces: ["kube-system", "vela-system", "cilium-test"], ingress: [{from: entities: ["cluster"]}]}
	expect: output: spec: endpointSelector: matchExpressions: [{key: "k8s:io.kubernetes.pod.namespace", operator: "NotIn", values: ["kube-system", "vela-system", "cilium-test"]}] @exact()
}

"an empty list exempts nothing, and leaves the selector empty": test.#ComponentRender & _cp & {
	parameter: {allNamespaces: true, exemptNamespaces: [], ingress: [{from: entities: ["cluster"]}]}
	expect: output: spec: endpointSelector: {} @exact()
}

"peers, ports and HTTP rules as on the trait, pods in any namespace": test.#ComponentRender & _cp & {
	parameter: {
		allNamespaces: true
		ingress: [
			{from: pods: {labels: app: "prometheus"}, ports: [{port: 9090}]},
			{from: pods: {namespace: "ingress", labels: app: "gateway"}, ports: [{port: 8080}], http: [{method: "GET"}]},
			{from: namespaces: ["ops"]},
			{from: entities: ["host"]},
			{from: cidrs: ["10.0.0.0/8"]},
		]
		egress: [{to: fqdns: [{pattern: "*.amazonaws.com"}], ports: [{port: 443}]}]
	}
	expect: output: spec: {
		ingress: [
			{
				fromEndpoints: [{matchLabels: {app: "prometheus"} @exact()}] @exact()
				toPorts: [{ports: [{port: "9090", protocol: "TCP"}] @exact()}] @exact()
			},
			{
				fromEndpoints: [{matchLabels: {app: "gateway", "k8s:io.kubernetes.pod.namespace": "ingress"} @exact()}] @exact()
				toPorts: [{ports: [{port: "8080", protocol: "TCP"}] @exact(), rules: {http: [{method: "GET"}] @exact()} @exact()}] @exact()
			},
			{fromEndpoints: [{matchLabels: {"k8s:io.kubernetes.pod.namespace": "ops"} @exact()}] @exact()},
			{fromEntities: ["host"]},
			{fromCIDR: ["10.0.0.0/8"]},
		] @exact()
		egress: [
			{
				toFQDNs: [{matchPattern: "*.amazonaws.com"}] @exact()
				toPorts: [{ports: [{port: "443", protocol: "TCP"}] @exact()}] @exact()
			},
			_dns,
		] @exact()
	}
}

// Refusals.

"no namespaces chosen is refused": test.#ComponentRender & _cp & {
	parameter: ingress: [{from: entities: ["cluster"]}]
	expect: error: =~"say which namespaces the policy covers: namespaces by name, namespaceLabels, or allNamespaces"
}

"two ways of choosing namespaces is refused": test.#ComponentRender & _cp & {
	parameter: {allNamespaces: true, namespaceLabels: policy: "restricted", ingress: [{from: entities: ["cluster"]}]}
	expect: error: =~"namespaces, namespaceLabels and allNamespaces each choose the namespaces the policy covers: set one"
}

"naming an exempt namespace is refused": test.#ComponentRender & _cp & {
	parameter: {namespaces: ["shop", "vela-system"], ingress: [{from: entities: ["cluster"]}]}
	expect: error: =~"namespaces names vela-system, which exemptNamespaces leaves out: take it out of exemptNamespaces to mean it"
}

"no rules and nothing denied is refused": test.#ComponentRender & _cp & {
	parameter: allNamespaces: true
	expect: error: =~"the policy has no ingress or egress rules: add rules, or set defaultDeny to deny a direction outright"
}

"an empty rule is refused": test.#ComponentRender & _cp & {
	parameter: {allNamespaces: true, ingress: [{}]}
	expect: error: =~"ingress rule 1 names neither a peer in from nor ports, which Cilium reads as deny all ingress"
}

"HTTP rules without ports are refused": test.#ComponentRender & _cp & {
	parameter: {allNamespaces: true, egress: [{to: entities: ["world"], http: [{path: "/"}]}]}
	expect: error: =~"egress rule 1 has http rules but no ports"
}

"HTTP rules on a UDP port are refused": test.#ComponentRender & _cp & {
	parameter: {allNamespaces: true, ingress: [{from: entities: ["world"], ports: [{port: 53, protocol: "UDP"}], http: [{path: "/"}]}]}
	expect: error: =~"ingress rule 1 has http rules on 53/UDP: HTTP rules need TCP ports"
}

"fqdns without allowDNS are refused": test.#ComponentRender & _cp & {
	parameter: {allNamespaces: true, allowDNS: false, egress: [{to: fqdns: [{name: "kubevela.io"}]}]}
	expect: error: =~"egress rule 1 allows fqdns, which needs allowDNS"
}

"same-app components aren't a peer of a cluster-wide policy": test.#ComponentRender & _cp & {
	parameter: {allNamespaces: true, ingress: [{from: components: ["web"]}]}
	expect: error: _
}

"a CIDR that isn't one is refused": test.#ComponentRender & _cp & {
	parameter: {allNamespaces: true, egress: [{to: cidrs: ["300.0.0.0/8"]}]}
	expect: error: =~"300\\.0\\.0\\.0/8"
}

"a port out of range is refused": test.#ComponentRender & _cp & {
	parameter: {allNamespaces: true, ingress: [{from: entities: ["world"], ports: [{port: 0}]}]}
	expect: error: =~"parameter\\.ingress\\.0\\.ports\\.0\\.port"
}

"an entity Cilium doesn't know is refused": test.#ComponentRender & _cp & {
	parameter: {allNamespaces: true, ingress: [{from: entities: ["everyone"]}]}
	expect: error: =~"parameter\\.ingress\\.0\\.from\\.entities"
}

// Health.

_cpStatus: _cp & {
	parameter: {
		namespaceLabels: policy: "restricted"
		ingress: [{from: namespaceLabels: policy: "restricted"}]
		egress: [{to: namespaceLabels: policy: "restricted"}]
	}
}

"healthy once Cilium validates it, saying what it covers and allows": test.#ComponentStatus & _cpStatus & {
	observed: output: status: conditions: [{type: "Valid", status: "True", reason: "", message: "Policy validation succeeded"}]
	expect: {
		healthy: true
		message: "Accepted by Cilium, for namespaces labelled policy=restricted: ingress from namespaces labelled policy=restricted; egress to namespaces labelled policy=restricted, and DNS"
		details: {valid: "True", ingressRules: "1", egressRules: "1", dns: "true", exempt: "kube-system, vela-system"}
	}
}

"refused by Cilium: unhealthy, with its message": test.#ComponentStatus & _cpStatus & {
	observed: output: status: conditions: [{type: "Valid", status: "False", reason: "", message: "Invalid CiliumClusterwideNetworkPolicy spec: bad"}]
	expect: {healthy: false, message: "Refused by Cilium: Invalid CiliumClusterwideNetworkPolicy spec: bad"}
}

"not validated yet": test.#ComponentStatus & _cp & {
	parameter: {namespaces: ["shop"], podLabels: tier: "db", defaultDeny: ingress: true}
	expect: {
		healthy: true
		message: "Applied; Cilium's operator hasn't validated it yet, for pods tier=db in namespaces shop: ingress denied"
		details: valid: "Unknown"
	}
}

"every namespace, with no exemptions": test.#ComponentStatus & _cp & {
	parameter: {allNamespaces: true, exemptNamespaces: [], egress: [{to: entities: ["world"]}], allowDNS: false}
	observed: output: status: conditions: [{type: "Valid", status: "True", reason: "", message: "Policy validation succeeded"}]
	expect: {
		message: "Accepted by Cilium, for every namespace: egress to world"
		details: exempt: ""
	}
}
