"cluster-policy": {
	type:        "component"
	alias:       "Cilium Cluster-wide Network Policy"
	description: "A baseline over many namespaces: a CiliumClusterwideNetworkPolicy over the pods in the namespaces it names or selects by label, or in every namespace, with the same rules as the network-policy trait. kube-system and vela-system are left out unless exemptNamespaces says otherwise."
	attributes: {
		workload: {
			definition: {
				apiVersion: "cilium.io/v2"
				kind:       "CiliumClusterwideNetworkPolicy"
			}
			type: "ciliumclusterwidenetworkpolicies.cilium.io"
		}
		status: {
			// Cilium's operator validates each policy and writes a Valid condition. The agents enforce it without waiting
			// on that, and the validator can be turned off, so no condition yet counts as healthy.
			healthPolicy: #"""
				_conditions: *context.output.status.conditions | []
				isHealth: len([for c in _conditions if c.type == "Valid" if c.status == "False" {c}]) == 0
				"""#
			customStatus: #"""
				import "strings"

				_conditions: *context.output.status.conditions | []
				_valid: [for c in _conditions if c.type == "Valid" {c}]
				_ingress: *parameter.ingress | []
				_egress: *parameter.egress | []
				_deny: *parameter.defaultDeny | {}
				_dnsRule: (*parameter.allowDNS | true) && (len(_egress) > 0 || (*_deny.egress | false))
				_exempt: *parameter.exemptNamespaces | ["kube-system", "vela-system"]
				_labels: {
					l: {...}
					out: strings.Join([for k, v in l {"\(k)=\(v)"}], ",")
				}
				_where: [
					if parameter.namespaces != _|_ {"namespaces \(strings.Join(parameter.namespaces, ", "))"},
					if parameter.namespaceLabels != _|_ {"namespaces labelled \((_labels & {l: parameter.namespaceLabels}).out)"},
					if len(_exempt) > 0 {"every namespace but \(strings.Join(_exempt, ", "))"},
					"every namespace",
				][0]
				_for: [if parameter.podLabels != _|_ {"pods \((_labels & {l: parameter.podLabels}).out) in \(_where)"}, _where][0]
				#Peer: {
					p: {...}
					out: [
						if p.pods != _|_ {"pods \((_labels & {l: *p.pods.labels | {}}).out)\([if p.pods.namespace != _|_ {" in \(p.pods.namespace)"}, ""][0])"},
						if p.namespaces != _|_ {"namespaces \(strings.Join(p.namespaces, ", "))"},
						if p.namespaceLabels != _|_ {"namespaces labelled \((_labels & {l: p.namespaceLabels}).out)"},
						if p.entities != _|_ {strings.Join(p.entities, ", ")},
						if p.cidrs != _|_ {strings.Join(p.cidrs, ", ")},
						if p.fqdns != _|_ {strings.Join([for f in p.fqdns {*f.name | f.pattern}], ", ")},
						"anywhere",
					][0]
				}
				#Rule: {
					r: {...}
					way: string
					_ports: [for p in *r.ports | [] {[if (*p.protocol | "TCP") == "TCP" {"\(p.port)"}, "\(p.port)/\(p.protocol)"][0]}]
					_http: [for h in *r.http | [] {strings.Join([for k in ["method", "path", "host"] if h[k] != _|_ {h[k]}], " ")}]
					out: "\(way) \((#Peer & {p: *r[way] | {}}).out)\([if len(_ports) > 0 {" on \(strings.Join(_ports, ", "))"}, ""][0])\([if len(_http) > 0 {" (\(strings.Join(_http, ", ")))"}, ""][0])"
				}
				_in: [
					if len(_ingress) > 0 {"ingress \(strings.Join([for r in _ingress {(#Rule & {"r": r, way: "from"}).out}], ", "))"},
					if len(_ingress) == 0 if (*_deny.ingress | false) {"ingress denied"},
				]
				_out: [
					if len(_egress) > 0 {"egress \(strings.Join([for r in _egress {(#Rule & {"r": r, way: "to"}).out}], ", "))\([if _dnsRule {", and DNS"}, ""][0])"},
					if len(_egress) == 0 if _dnsRule {"egress to DNS only"},
					if len(_egress) == 0 if !_dnsRule if (*_deny.egress | false) {"egress denied"},
				]
				_summary: "for \(_for): \(strings.Join([for s in _in {s}, for s in _out {s}], "; "))"
				message: [
					for c in _valid if c.status == "False" {"Refused by Cilium: \(*c.message | c.reason)"},
					for c in _valid if c.status == "True" {"Accepted by Cilium, \(_summary)"},
					"Applied; Cilium's operator hasn't validated it yet, \(_summary)",
				][0]
				"""#
			details: #"""
				import "strings"

				$conditions: *context.output.status.conditions | []
				$valid: [for c in $conditions if c.type == "Valid" {c.status}]
				$egress: *parameter.egress | []
				$deny: *parameter.defaultDeny | {}
				valid: [for s in $valid {s}, "Unknown"][0]
				ingressRules: "\(len(*parameter.ingress | []))"
				egressRules: "\(len($egress))"
				dns: "\((*parameter.allowDNS | true) && (len($egress) > 0 || (*$deny.egress | false)))"
				exempt: strings.Join(*parameter.exemptNamespaces | ["kube-system", "vela-system"], ", ")
				"""#
		}
	}
}

template: {
	let Ingress = *parameter.ingress | []
	let Egress = *parameter.egress | []
	let Deny = *parameter.defaultDeny | {}
	let DenyIn = *Deny.ingress | false
	let DenyOut = *Deny.egress | false
	// Lookups to the cluster's DNS, through Cilium's DNS proxy, which is how toFQDNs learns the names' addresses.
	let DNS = parameter.allowDNS && (len(Egress) > 0 || DenyOut)

	// A peer as Cilium's from* or to* fields: way is "from" or "to".
	#Peer: {
		p: {...}
		way: string
		out: {
			if p.pods != _|_ {
				"\(way)Endpoints": [{matchLabels: {
					for k, v in *p.pods.labels | {} {(k): v}
					if p.pods.namespace != _|_ {"k8s:io.kubernetes.pod.namespace": p.pods.namespace}
				}}]
			}
			if p.namespaces != _|_ {
				"\(way)Endpoints": [for n in p.namespaces {matchLabels: "k8s:io.kubernetes.pod.namespace": n}]
			}
			if p.namespaceLabels != _|_ {
				"\(way)Endpoints": [{matchLabels: {for k, v in p.namespaceLabels {"k8s:io.cilium.k8s.namespace.labels.\(k)": v}}}]
			}
			if p.entities != _|_ {"\(way)Entities": p.entities}
			if p.cidrs != _|_ {"\(way)CIDR": p.cidrs}
			if p.fqdns != _|_ {
				toFQDNs: [for f in p.fqdns {
					if f.name != _|_ {matchName: f.name}
					if f.pattern != _|_ {matchPattern: f.pattern}
				}]
			}
		}
	}
	#Rule: {
		r: {...}
		way: string
		out: {
			if r[way] != _|_ {(#Peer & {p: r[way], "way": way}).out}
			if r.ports != _|_ {
				toPorts: [{
					ports: [for p in r.ports {port: "\(p.port)", protocol: p.protocol}]
					if r.http != _|_ {rules: http: [for h in r.http {
						if h.method != _|_ {method: h.method}
						if h.path != _|_ {path: h.path}
						if h.host != _|_ {host: h.host}
					}]}
				}]
			}
		}
	}

	let Exempt = *parameter.exemptNamespaces | ["kube-system", "vela-system"]
	let Chosen = [for k in ["namespaces", "namespaceLabels"] if parameter[k] != _|_ {k}, if parameter.allNamespaces {"allNamespaces"}]

	output: {
		apiVersion: "cilium.io/v2"
		kind:       "CiliumClusterwideNetworkPolicy"
		metadata: name: context.name
		spec: {
			// The exempt namespaces are left out of every selection, so a baseline can't cut KubeVela off the API
			// server or its webhooks.
			endpointSelector: {
				if parameter.namespaceLabels != _|_ || parameter.podLabels != _|_ {
					matchLabels: {
						for k, v in *parameter.namespaceLabels | {} {"k8s:io.cilium.k8s.namespace.labels.\(k)": v}
						for k, v in *parameter.podLabels | {} {(k): v}
					}
				}
				if parameter.namespaces != _|_ || len(Exempt) > 0 {
					matchExpressions: [
						if parameter.namespaces != _|_ {key: "k8s:io.kubernetes.pod.namespace", operator: "In", values: parameter.namespaces},
						if len(Exempt) > 0 {key: "k8s:io.kubernetes.pod.namespace", operator: "NotIn", values: Exempt},
					]
				}
			}
			if parameter.defaultDeny != _|_ {enableDefaultDeny: parameter.defaultDeny}
			if len(Ingress) > 0 {
				ingress: [for r in Ingress {(#Rule & {"r": r, way: "from"}).out}]
			}
			if len(Egress) > 0 || DNS {
				egress: [
					for r in Egress {(#Rule & {"r": r, way: "to"}).out},
					if DNS {
						toEndpoints: [{matchLabels: {"k8s:io.kubernetes.pod.namespace": "kube-system", "k8s:k8s-app": "kube-dns"}}]
						toPorts: [{ports: [{port: "53", protocol: "ANY"}], rules: dns: [{matchPattern: "*"}]}]
					},
				]
			}
		}
	}

	#Problems: {
		rules: [...{...}]
		way:  string
		dir:  string
		verb: string
		out: [
			for i, r in rules if r[way] == _|_ if r.ports == _|_ {
				"\(dir) rule \(i+1) names neither a peer in \(way) nor ports, which Cilium reads as deny all \(dir): say \(verb), or set defaultDeny.\(dir) to mean it"
			},
			for i, r in rules if r.http != _|_ if r.ports == _|_ {
				"\(dir) rule \(i+1) has http rules but no ports: HTTP rules apply to the TCP ports listed beside them"
			},
			for i, r in rules if r.http != _|_ if r.ports != _|_ for p in r.ports if p.protocol != "TCP" {
				"\(dir) rule \(i+1) has http rules on \(p.port)/\(p.protocol): HTTP rules need TCP ports"
			},
			for i, r in rules if r[way] != _|_ if r[way].fqdns != _|_ if !parameter.allowDNS {
				"\(dir) rule \(i+1) allows fqdns, which needs allowDNS: Cilium learns the names' addresses from the DNS answers its proxy sees"
			},
		]
	}
	errs: [
		if len(Chosen) == 0 {"say which namespaces the policy covers: namespaces by name, namespaceLabels, or allNamespaces"},
		if len(Chosen) > 1 {"namespaces, namespaceLabels and allNamespaces each choose the namespaces the policy covers: set one"},
		for n in *parameter.namespaces | [] for e in Exempt if n == e {
			"namespaces names \(n), which exemptNamespaces leaves out: take it out of exemptNamespaces to mean it"
		},
		if len(Ingress) == 0 if len(Egress) == 0 if !DenyIn if !DenyOut {
			"the policy has no ingress or egress rules: add rules, or set defaultDeny to deny a direction outright"
		},
		for e in (#Problems & {rules: Ingress, way: "from", dir: "ingress", verb: "who it allows"}).out {e},
		for e in (#Problems & {rules: Egress, way: "to", dir: "egress", verb: "what it allows"}).out {e},
	]

	#Ports: [...{
		// +usage=Port number
		// +ui:label=Port
		port: int & >=1 & <=65535
		// +usage=Protocol. ANY matches TCP, UDP and SCTP
		// +ui:label=Protocol
		protocol: *"TCP" | "UDP" | "SCTP" | "ANY"
	}]
	#HTTP: [...{
		// +usage=HTTP method, a regular expression such as GET or GET|HEAD. Default: any
		// +ui:label=Method
		// +ui:placeholder=GET
		method?: string
		// +usage=URL path, a regular expression matched against the whole path, such as /api/.*. Default: any
		// +ui:label=Path
		// +ui:placeholder=/api/.*
		path?: string
		// +usage=Host header, a regular expression. Default: any
		// +ui:label=Host
		host?: string
	}]
	#Labels: {[string]: string}
	#CIDR: string & =~"^((25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])\\.){3}(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])/([0-9]|[12][0-9]|3[0-2])$|^[0-9a-fA-F:]*:[0-9a-fA-F:]*/([0-9]|[1-9][0-9]|1[01][0-9]|12[0-8])$"
	#Entity: "world" | "cluster" | "host" | "remote-node" | "kube-apiserver" | "ingress" | "all"

	parameter: {
		// +usage=The namespaces the policy covers, by name. Set one of namespaces, namespaceLabels and allNamespaces
		// +ui:label=Namespaces
		namespaces?: [...string]
		// +usage=The namespaces the policy covers, by the labels they carry, such as policy: restricted
		// +ui:label=Namespaces By Label
		namespaceLabels?: #Labels
		// +usage=Cover every namespace but the exempt ones
		// +ui:label=All Namespaces
		allNamespaces: *false | bool
		// +usage=Only pods carrying these labels, in the namespaces covered. Default: every pod
		// +ui:label=Pod Labels
		podLabels?: #Labels
		// +usage=Namespaces the policy never covers, whatever the rest selects, so a baseline can't cut KubeVela or the cluster's own pods off. Default: kube-system and vela-system
		// +ui:label=Exempt Namespaces
		// +ui:advanced
		exemptNamespaces?: [...string]
		// +usage=What may reach the selected pods. Each rule allows one kind of peer, on its ports if it lists any. Once a policy has an ingress rule, anything no rule allows is dropped
		// +ui:label=Ingress
		ingress?: [...{
			// +usage=Who may connect: one kind of peer. Leave unset, with ports, to allow anyone on those ports
			// +ui:label=From
			// +ui:oneOf
			from?: close({
				// +usage=Pods by label, in any namespace unless namespace is set
				// +ui:label=Pods
				pods: {
					// +usage=Labels the pods carry
					// +ui:label=Labels
					labels: #Labels
					// +usage=Their namespace. Default: any
					// +ui:label=Namespace
					namespace?: string
				}
			}) | close({
				// +usage=Every pod in these namespaces
				// +ui:label=Namespaces
				namespaces: [...string]
			}) | close({
				// +usage=Every pod in the namespaces carrying these labels
				// +ui:label=Namespaces By Label
				namespaceLabels: #Labels
			}) | close({
				// +usage=Cilium's entities: world (outside the cluster), cluster, host, remote-node, kube-apiserver, ingress (Cilium's own ingress), all
				// +ui:label=Entities
				entities: [...#Entity]
			}) | close({
				// +usage=Addresses outside the cluster, as CIDRs, such as 10.0.0.0/8
				// +ui:label=CIDRs
				cidrs: [...#CIDR]
			})
			// +usage=Ports on the selected pods the rule allows. Default: every port
			// +ui:label=Ports
			ports?: #Ports
			// +usage=HTTP requests the rule allows on its ports, any one of which a request must match; anything else gets 403 from Cilium's proxy. Needs TCP ports
			// +ui:label=HTTP
			// +ui:advanced
			http?: #HTTP
		}]
		// +usage=What the selected pods may reach. Each rule allows one kind of peer, on its ports if it lists any. Once a policy has an egress rule, anything no rule allows is dropped, apart from DNS while allowDNS is on
		// +ui:label=Egress
		egress?: [...{
			// +usage=What it may connect to: one kind of peer. Leave unset, with ports, to allow anything on those ports
			// +ui:label=To
			// +ui:oneOf
			to?: close({
				// +usage=Pods by label, in any namespace unless namespace is set
				// +ui:label=Pods
				pods: {
					// +usage=Labels the pods carry
					// +ui:label=Labels
					labels: #Labels
					// +usage=Their namespace. Default: any
					// +ui:label=Namespace
					namespace?: string
				}
			}) | close({
				// +usage=Every pod in these namespaces
				// +ui:label=Namespaces
				namespaces: [...string]
			}) | close({
				// +usage=Every pod in the namespaces carrying these labels
				// +ui:label=Namespaces By Label
				namespaceLabels: #Labels
			}) | close({
				// +usage=Cilium's entities: world (outside the cluster), cluster, host, remote-node, kube-apiserver, ingress (Cilium's own ingress), all
				// +ui:label=Entities
				entities: [...#Entity]
			}) | close({
				// +usage=Addresses outside the cluster, as CIDRs, such as 10.0.0.0/8
				// +ui:label=CIDRs
				cidrs: [...#CIDR]
			}) | close({
				// +usage=DNS names, exact or with * wildcards. Cilium allows the addresses its DNS proxy sees them resolve to, so allowDNS must stay on
				// +ui:label=DNS Names
				fqdns: [...close({
					// +usage=An exact name, such as kubevela.io
					// +ui:label=Name
					name: string & =~"^[A-Za-z0-9]([-A-Za-z0-9.]*[A-Za-z0-9])?\\.?$"
				}) | close({
					// +usage=A pattern, with * matching any characters, such as *.github.com
					// +ui:label=Pattern
					pattern: string & =~"^[-A-Za-z0-9.*]+$"
				})]
			})
			// +usage=Ports on the peer the rule allows. Default: every port
			// +ui:label=Ports
			ports?: #Ports
			// +usage=HTTP requests the rule allows on its ports, any one of which a request must match; anything else gets 403 from Cilium's proxy. Needs TCP ports
			// +ui:label=HTTP
			// +ui:advanced
			http?: #HTTP
		}]
		// +usage=Allow DNS lookups to the cluster's DNS whenever the policy limits egress, through Cilium's DNS proxy, which DNS names in egress need
		// +ui:label=Allow DNS
		// +ui:advanced
		allowDNS: *true | bool
		// +usage=Cilium's default deny for each direction. Default: on for a direction with rules, so anything they don't allow is dropped. Set false to make the rules only add to other policies; set true for a direction with no rules to drop all of it
		// +ui:label=Default Deny
		// +ui:advanced
		defaultDeny?: {
			// +usage=Default deny for traffic into the selected pods
			// +ui:label=Ingress
			ingress?: bool
			// +usage=Default deny for traffic out of the selected pods
			// +ui:label=Egress
			egress?: bool
		}
	}
}
