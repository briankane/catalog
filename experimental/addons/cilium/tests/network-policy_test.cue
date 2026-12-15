import "vela/test"

_np: {
	definition: "cilium/v1alpha1/network-policy"
	context: {name: "api", namespace: "shop", appName: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "api", spec: template: spec: containers: [{name: "api", image: "api"}]}
}

// The component's own pods, by the labels KubeVela gives them.
_self: {"app.oam.dev/name": "shop", "app.oam.dev/component": "api"}

// The egress rule allowDNS adds: lookups to the cluster's DNS, through Cilium's DNS proxy.
_dns: {
	toEndpoints: [{matchLabels: {"k8s:io.kubernetes.pod.namespace": "kube-system", "k8s:k8s-app": "kube-dns"} @exact()}] @exact()
	toPorts: [{
		ports: [{port: "53", protocol: "ANY"}] @exact()
		rules: {dns: [{matchPattern: "*"}] @exact()} @exact()
	}] @exact()
}

"lets another component of the app reach this one on a port, selecting the component's pods": test.#TraitRender & _np & {
	parameter: ingress: [{from: components: ["frontend"], ports: [{port: 8080}]}]
	expect: outputs: "network-policy": {
		apiVersion: "cilium.io/v2"
		kind:       "CiliumNetworkPolicy"
		metadata: {name: "api", namespace: "shop"}
		spec: {
			endpointSelector: {matchLabels: _self @exact()} @exact()
			ingress: [{
				fromEndpoints: [{matchLabels: {"app.oam.dev/name": "shop", "app.oam.dev/component": "frontend"} @exact()}] @exact()
				toPorts: [{ports: [{port: "8080", protocol: "TCP"}] @exact()}] @exact()
			}] @exact()
		} @exact()
	}
}

"each peer kind on ingress, as Cilium writes it": test.#TraitRender & _np & {
	parameter: ingress: [
		{from: components: ["frontend", "admin"]},
		{from: pods: {namespace: "ops", labels: {app: "probe"}}},
		{from: pods: labels: {role: "batch"}},
		{from: namespaces: ["ops", "monitoring"]},
		{from: namespaceLabels: {team: "payments"}},
		{from: entities: ["world", "cluster"]},
		{from: cidrs: ["10.0.0.0/8", "fd00::/8"]},
	]
	expect: outputs: "network-policy": spec: ingress: [
		{fromEndpoints: [
			{matchLabels: {"app.oam.dev/name": "shop", "app.oam.dev/component": "frontend"} @exact()},
			{matchLabels: {"app.oam.dev/name": "shop", "app.oam.dev/component": "admin"} @exact()},
		] @exact()},
		{fromEndpoints: [{matchLabels: {app: "probe", "k8s:io.kubernetes.pod.namespace": "ops"} @exact()}] @exact()},
		{fromEndpoints: [{matchLabels: {role: "batch"} @exact()}] @exact()},
		{fromEndpoints: [
			{matchLabels: {"k8s:io.kubernetes.pod.namespace": "ops"} @exact()},
			{matchLabels: {"k8s:io.kubernetes.pod.namespace": "monitoring"} @exact()},
		] @exact()},
		{fromEndpoints: [{matchLabels: {"k8s:io.cilium.k8s.namespace.labels.team": "payments"} @exact()}] @exact()},
		{fromEntities: ["world", "cluster"]},
		{fromCIDR: ["10.0.0.0/8", "fd00::/8"]},
	] @exact()
}

"each peer kind on egress, with names and patterns, and the DNS rule last": test.#TraitRender & _np & {
	parameter: egress: [
		{to: components: ["redis"], ports: [{port: 6379}]},
		{to: entities: ["kube-apiserver"]},
		{to: cidrs: ["192.168.0.0/16"], ports: [{port: 5432}]},
		{to: fqdns: [{name: "kubevela.io"}, {pattern: "*.github.com"}], ports: [{port: 443}]},
	]
	expect: outputs: "network-policy": spec: {
		ingress?: _|_
		egress: [
			{
				toEndpoints: [{matchLabels: {"app.oam.dev/name": "shop", "app.oam.dev/component": "redis"} @exact()}] @exact()
				toPorts: [{ports: [{port: "6379", protocol: "TCP"}] @exact()}] @exact()
			},
			{toEntities: ["kube-apiserver"]},
			{
				toCIDR: ["192.168.0.0/16"]
				toPorts: [{ports: [{port: "5432", protocol: "TCP"}] @exact()}] @exact()
			},
			{
				toFQDNs: [{matchName: "kubevela.io"}, {matchPattern: "*.github.com"}] @exact()
				toPorts: [{ports: [{port: "443", protocol: "TCP"}] @exact()}] @exact()
			},
			_dns,
		] @exact()
	}
}

"ports take each protocol, and a rule with ports alone allows any peer on them": test.#TraitRender & _np & {
	parameter: ingress: [{ports: [{port: 53, protocol: "UDP"}, {port: 9000, protocol: "SCTP"}, {port: 7000, protocol: "ANY"}]}]
	expect: outputs: "network-policy": spec: ingress: [{
		toPorts: [{ports: [{port: "53", protocol: "UDP"}, {port: "9000", protocol: "SCTP"}, {port: "7000", protocol: "ANY"}] @exact()}] @exact()
	}] @exact()
}

"HTTP rules go with the rule's ports": test.#TraitRender & _np & {
	parameter: ingress: [{
		from: components: ["frontend"]
		ports: [{port: 8080}]
		http: [{method: "GET", path: "/api/.*"}, {method: "POST", path: "/api/orders", host: "shop.example.com"}]
	}]
	expect: outputs: "network-policy": spec: ingress: [{
		fromEndpoints: [_]
		toPorts: [{
			ports: [{port: "8080", protocol: "TCP"}]
			rules: {http: [{method: "GET", path: "/api/.*"}, {method: "POST", path: "/api/orders", host: "shop.example.com"}] @exact()} @exact()
		}] @exact()
	}]
}

"no DNS rule without egress rules, so ingress alone leaves egress open": test.#TraitRender & _np & {
	parameter: ingress: [{from: entities: ["world"]}]
	expect: outputs: "network-policy": spec: egress?: _|_
}

"allowDNS false leaves the DNS rule out": test.#TraitRender & _np & {
	parameter: {allowDNS: false, egress: [{to: entities: ["world"]}]}
	expect: outputs: "network-policy": spec: egress: [{toEntities: ["world"]}] @exact()
}

"defaultDeny is Cilium's enableDefaultDeny, and denying egress outright still allows DNS": test.#TraitRender & _np & {
	parameter: {defaultDeny: {ingress: true, egress: true}}
	expect: outputs: "network-policy": spec: {
		enableDefaultDeny: {ingress: true, egress: true} @exact()
		ingress?: _|_
		egress: [_dns] @exact()
	}
}

"defaultDeny false makes the rules additive, and is written only when set": test.#TraitRender & _np & {
	parameter: {defaultDeny: ingress: false, ingress: [{from: components: ["frontend"]}]}
	expect: outputs: "network-policy": spec: enableDefaultDeny: {ingress: false} @exact()
}

"selects only the component's pods, whatever else the workload carries": test.#TraitRender & _np & {
	workload: spec: template: metadata: labels: {"app.oam.dev/name": "shop", "app.oam.dev/component": "api", version: "v2"}
	parameter: ingress: [{from: entities: ["cluster"]}]
	expect: outputs: "network-policy": spec: endpointSelector: {matchLabels: _self @exact()} @exact()
}

// Refusals.

"a policy with no rules and nothing denied is refused": test.#TraitRender & _np & {
	parameter: {}
	expect: error: =~"the policy has no ingress or egress rules: add rules, or set defaultDeny to deny a direction outright"
}

"defaultDeny false in both directions with no rules is refused too": test.#TraitRender & _np & {
	parameter: defaultDeny: {ingress: false, egress: false}
	expect: error: =~"the policy has no ingress or egress rules"
}

"an empty ingress rule is refused, as Cilium reads it as deny all": test.#TraitRender & _np & {
	parameter: ingress: [{from: components: ["frontend"]}, {}]
	expect: error: =~"ingress rule 2 names neither a peer in from nor ports, which Cilium reads as deny all ingress: say who it allows, or set defaultDeny.ingress to mean it"
}

"an empty egress rule is refused": test.#TraitRender & _np & {
	parameter: egress: [{}]
	expect: error: =~"egress rule 1 names neither a peer in to nor ports, which Cilium reads as deny all egress: say what it allows, or set defaultDeny.egress to mean it"
}

"HTTP rules without ports are refused": test.#TraitRender & _np & {
	parameter: ingress: [{from: components: ["frontend"], http: [{method: "GET"}]}]
	expect: error: =~"ingress rule 1 has http rules but no ports: HTTP rules apply to the TCP ports listed beside them"
}

"HTTP rules on a port that isn't TCP are refused": test.#TraitRender & _np & {
	parameter: egress: [{to: entities: ["world"], ports: [{port: 443}, {port: 53, protocol: "UDP"}], http: [{path: "/"}]}]
	expect: error: =~"egress rule 1 has http rules on 53/UDP: HTTP rules need TCP ports"
}

"fqdns without allowDNS are refused": test.#TraitRender & _np & {
	parameter: {allowDNS: false, egress: [{to: fqdns: [{name: "kubevela.io"}]}]}
	expect: error: =~"egress rule 1 allows fqdns, which needs allowDNS: Cilium learns the names' addresses from the DNS answers its proxy sees"
}

"two peer kinds in one rule are refused, as Cilium takes one": test.#TraitRender & _np & {
	parameter: ingress: [{from: {components: ["frontend"], entities: ["world"]}}]
	expect: error: _
}

"fqdns on ingress are refused": test.#TraitRender & _np & {
	parameter: ingress: [{from: fqdns: [{name: "kubevela.io"}]}]
	expect: error: _
}

"a CIDR that isn't one is refused": test.#TraitRender & _np & {
	parameter: ingress: [{from: cidrs: ["10.0.0.0/33"]}]
	expect: error: =~"10\\.0\\.0\\.0/33"
}

"a port out of range is refused": test.#TraitRender & _np & {
	parameter: ingress: [{from: entities: ["world"], ports: [{port: 70000}]}]
	expect: error: =~"70000"
}

"an entity Cilium doesn't know is refused": test.#TraitRender & _np & {
	parameter: egress: [{to: entities: ["internet"]}]
	expect: error: =~"parameter\\.egress\\.0\\.to\\.entities"
}

// Health, from the Valid condition Cilium's operator writes.

_npStatus: {
	definition: "fixtures/webservice"
	context: {name: "api", namespace: "shop", appName: "shop"}
	parameter: image: "api:1.0"
	_trait: {...}
	traits: [{definition: "cilium/v1alpha1/network-policy", parameter: _trait}]
}

_guide: {
	ingress: [{from: components: ["frontend"], ports: [{port: 8080}], http: [{method: "GET", path: "/api/.*"}]}]
	egress: [{to: fqdns: [{name: "kubevela.io"}], ports: [{port: 443}]}]
}

"healthy once Cilium validates it, saying what it allows": test.#ComponentStatus & _npStatus & {
	_trait: _guide
	observed: traits: "cilium-v1alpha1-network-policy": outputs: "network-policy": status: conditions: [{type: "Valid", status: "True", reason: "", message: "Policy validation succeeded"}]
	expect: traits: "cilium-v1alpha1-network-policy": {
		healthy: true
		message: "Accepted by Cilium: ingress from frontend on 8080 (GET /api/.*); egress to kubevela.io on 443, and DNS"
		details: {valid: "True", ingressRules: "1", egressRules: "1", dns: "true"}
	}
}

"refused by Cilium's validator: unhealthy, with Cilium's message": test.#ComponentStatus & _npStatus & {
	_trait: _guide
	observed: traits: "cilium-v1alpha1-network-policy": outputs: "network-policy": status: conditions: [{type: "Valid", status: "False", reason: "", message: "Invalid CiliumNetworkPolicy spec: L7 rules can only apply to TCP (not UDP) except for DNS rules"}]
	expect: traits: "cilium-v1alpha1-network-policy": {
		healthy: false
		message: "Refused by Cilium: Invalid CiliumNetworkPolicy spec: L7 rules can only apply to TCP (not UDP) except for DNS rules"
		details: valid: "False"
	}
}

"not validated yet is healthy, since enforcement doesn't wait on the validator": test.#ComponentStatus & _npStatus & {
	_trait: _guide
	expect: traits: "cilium-v1alpha1-network-policy": {
		healthy: true
		message: "Applied; Cilium's operator hasn't validated it yet: ingress from frontend on 8080 (GET /api/.*); egress to kubevela.io on 443, and DNS"
		details: valid: "Unknown"
	}
}

"the message names each peer kind, protocol and denied direction": test.#ComponentStatus & _npStatus & {
	_trait: {
		defaultDeny: egress: true
		allowDNS: false
		ingress: [
			{from: pods: {namespace: "ops", labels: {app: "probe"}}},
			{from: namespaces: ["ops", "monitoring"], ports: [{port: 53, protocol: "UDP"}, {port: 8080}]},
			{from: namespaceLabels: {team: "payments"}},
			{from: entities: ["world"]},
			{from: cidrs: ["10.0.0.0/8"]},
			{ports: [{port: 9090}]},
			{from: components: ["web"], ports: [{port: 80}], http: [{path: "/healthz"}, {method: "POST"}]},
		]
	}
	observed: traits: "cilium-v1alpha1-network-policy": outputs: "network-policy": status: conditions: [{type: "Valid", status: "True", reason: "", message: "Policy validation succeeded"}]
	expect: traits: "cilium-v1alpha1-network-policy": {
		healthy: true
		message: "Accepted by Cilium: ingress from pods app=probe in ops, from namespaces ops, monitoring on 53/UDP, 8080, from namespaces labelled team=payments, from world, from 10.0.0.0/8, from anywhere on 9090, from web on 80 (/healthz, POST); egress denied"
		details: {ingressRules: "7", egressRules: "0", dns: "false"}
	}
}
