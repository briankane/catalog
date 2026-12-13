authorization: {
	type:        "trait"
	description: "Says who may call each of the component's ports: a Linkerd Server per port, allowing only the service accounts, namespaces or networks listed and denying the rest, with an optional rate limit on HTTP traffic. Needs the component in the mesh."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "jobs.batch", "cronjobs.batch"]
		podDisruptive: false
		status: {
			// Servers and their authorizations carry no status; a rate limit says whether Linkerd accepted it.
			healthPolicy: #"""
				_refused: [for k, o in context.outputs if k =~ "^rate-limit-" for c in *o.status.conditions | [] if c.type == "Accepted" if c.status == "False" {c}]
				isHealth: len(_refused) == 0
				"""#
			// parameter here is as written, without its defaults.
			customStatus: #"""
				import (
					"list"
					"strings"
				)

				_ports: *parameter.ports | []
				_and: {
					in: [...string]
					out: [
						if len(in) == 0 {""},
						if len(in) == 1 {in[0]},
						strings.Join(list.Slice(in, 0, len(in)-1), ", ") + " and " + in[len(in)-1],
					][0]
				}
				_names: {
					what: string
					in: [...string]
					out: [if len(in) == 1 {"\(what) \(in[0])"}, "\(what)s \(strings.Join(in, ", "))"][0]
				}
				_callers: {
					p: {...}
					_allow: *p.allow | {}
					_accounts: [for a in *_allow.serviceAccounts | [] {[if a.namespace != _|_ {"\(a.name) (\(a.namespace))"}, a.name][0]}]
					_namespaces: *_allow.namespaces | []
					_networks: *_allow.networks | []
					out: (_and & {in: [
						if len(_accounts) > 0 {(_names & {what: "service account", in: _accounts}).out},
						if len(_namespaces) > 0 {(_names & {what: "namespace", in: _namespaces}).out},
						if len(_networks) > 0 {(_names & {what: "network", in: _networks}).out},
					]}).out
				}
				_limit: {
					p: {...}
					_rl: *p.rateLimit | {}
					out: [
						if _rl.total != _|_ {", at most \(_rl.total) requests a second"},
						if _rl.perIdentity != _|_ {", at most \(_rl.perIdentity) requests a second from each caller"},
						"",
					][0]
				}
				_refused: [for p in _ports if context.outputs["rate-limit-\(p.port)"] != _|_ for c in *context.outputs["rate-limit-\(p.port)"].status.conditions | [] if c.type == "Accepted" if c.status == "False" {
					"Port \(p.port)'s rate limit is not accepted: \(*c.reason | "Refused"), \(*c.message | "")"
				}]
				message: [
					if len(_refused) > 0 {_refused[0]},
					strings.Join([for p in _ports {
						[
							if (*p.deny | false) {"Port \(p.port): no caller"},
							"Port \(p.port): \((_callers & {"p": p}).out) may call it\((_limit & {"p": p}).out)",
						][0]
					}], ". "),
				][0]
				"""#
			details: #"""
				import "strings"

				ports: strings.Join([for p in *parameter.ports | [] {"\(p.port)"}], ", ")
				"""#
		}
	}
}

template: {
	let Ports = parameter.ports
	let Group = "policy.linkerd.io"

	#Entry: {
		p: {...}
		_allow: *p.allow | {}
		_identities: [
			for a in *_allow.serviceAccounts | [] {kind: "ServiceAccount", name: a.name, namespace: *a.namespace | context.namespace},
			for n in *_allow.namespaces | [] {kind: "Namespace", name: n},
		]
		_networks: *_allow.networks | []
		server:     "\(context.name)-\(p.port)"
		identities: _identities
		networks:   _networks
	}

	outputs: {
		for p in Ports {
			let E = #Entry & {"p": p}
			"server-\(p.port)": {
				apiVersion: "\(Group)/v1beta3"
				kind:       "Server"
				metadata: {name: E.server, namespace: context.namespace}
				spec: {
					podSelector: matchLabels: "app.oam.dev/component": context.name
					port:          p.port
					proxyProtocol: p.protocol
					// What no authorization lets in is refused.
					accessPolicy: "deny"
				}
			}
			if !p.deny if len(E.identities) > 0 {
				"identities-\(p.port)": {
					apiVersion: "\(Group)/v1alpha1"
					kind:       "MeshTLSAuthentication"
					metadata: {name: "\(E.server)-identities", namespace: context.namespace}
					spec: identityRefs: E.identities
				}
				"allow-identities-\(p.port)": {
					apiVersion: "\(Group)/v1alpha1"
					kind:       "AuthorizationPolicy"
					metadata: {name: "\(E.server)-identities", namespace: context.namespace}
					spec: {
						targetRef: {group: Group, kind: "Server", name: E.server}
						requiredAuthenticationRefs: [{group: Group, kind: "MeshTLSAuthentication", name: "\(E.server)-identities"}]
					}
				}
			}
			// A policy's authentications must all match, so networks get a policy of their own: either lets a caller in.
			if !p.deny if len(E.networks) > 0 {
				"networks-\(p.port)": {
					apiVersion: "\(Group)/v1alpha1"
					kind:       "NetworkAuthentication"
					metadata: {name: "\(E.server)-networks", namespace: context.namespace}
					spec: networks: [for n in E.networks {cidr: n}]
				}
				"allow-networks-\(p.port)": {
					apiVersion: "\(Group)/v1alpha1"
					kind:       "AuthorizationPolicy"
					metadata: {name: "\(E.server)-networks", namespace: context.namespace}
					spec: {
						targetRef: {group: Group, kind: "Server", name: E.server}
						requiredAuthenticationRefs: [{group: Group, kind: "NetworkAuthentication", name: "\(E.server)-networks"}]
					}
				}
			}
			if p.rateLimit != _|_ {
				"rate-limit-\(p.port)": {
					apiVersion: "\(Group)/v1alpha1"
					kind:       "HTTPLocalRateLimitPolicy"
					metadata: {name: E.server, namespace: context.namespace}
					spec: {
						targetRef: {group: Group, kind: "Server", name: E.server}
						if p.rateLimit.total != _|_ {total: requestsPerSecond: p.rateLimit.total}
						if p.rateLimit.perIdentity != _|_ {identity: requestsPerSecond: p.rateLimit.perIdentity}
					}
				}
			}
		}
	}

	errs: [
		if len(Ports) == 0 {"ports is empty: give each port to authorize"},
		for i, p in Ports for j, q in Ports if j < i if "\(q.port)" == "\(p.port)" {"port \(p.port) is listed twice: one entry per port"},
		for p in Ports let E = #Entry & {"p": p} if !p.deny if len(E.identities) == 0 if len(E.networks) == 0 {
			"port \(p.port) says neither who may call it nor deny: true. An empty allow-list denies every caller: list them under allow, or set deny to mean it"
		},
		for p in Ports let E = #Entry & {"p": p} if p.deny if len(E.identities)+len(E.networks) > 0 {
			"port \(p.port) has both allow and deny: true, and deny refuses every caller: drop one"
		},
		for p in Ports if p.rateLimit != _|_ if p.protocol == "opaque" || p.protocol == "TLS" {
			"port \(p.port) limits requests, and its protocol is \(p.protocol): a rate limit counts HTTP requests, so set protocol to HTTP/1, HTTP/2, gRPC or unknown"
		},
		for p in Ports if p.rateLimit != _|_ if p.rateLimit.total == _|_ if p.rateLimit.perIdentity == _|_ {
			"port \(p.port)'s rateLimit sets no limit: give total, perIdentity or both"
		},
	]

	parameter: {
		// +usage=The ports to authorize, each a Server of its own. A port with no entry takes the mesh's default inbound policy
		// +ui:label=Ports
		// +ui:rowKey=port
		// +ui:itemLabel=port
		ports: [...{
			// +usage=The container port, by number or by name, as the pod declares it
			// +ui:label=Port
			// +ui:placeholder=8080
			port: int & >=1 & <=65535 | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,15}$"
			// +usage=What the port speaks. unknown: Linkerd detects it. HTTP/1, HTTP/2 and gRPC skip detection. opaque: TCP passed on unread, for protocols where the server speaks first. TLS: the application's own TLS, passed through
			// +ui:label=Protocol
			// +ui:optionLabel=unknown:Detect
			// +ui:optionLabel=HTTP/1:HTTP/1
			// +ui:optionLabel=HTTP/2:HTTP/2
			// +ui:optionLabel=gRPC:gRPC
			// +ui:optionLabel=opaque:Opaque TCP
			// +ui:optionLabel=TLS:TLS
			protocol: *"unknown" | "HTTP/1" | "HTTP/2" | "gRPC" | "opaque" | "TLS"
			// +usage=Who may call the port: any of the service accounts, namespaces or networks listed. Service accounts and namespaces need the caller in the mesh, as its identity comes from its proxy
			// +ui:label=Allow
			allow?: {
				// +usage=Service accounts the caller runs as
				// +ui:label=Service Accounts
				// +ui:itemLabel=name
				serviceAccounts?: [...{
					// +usage=Service account name
					// +ui:label=Name
					name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
					// +usage=Its namespace. Default: the component's
					// +ui:label=Namespace
					namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
				}]
				// +usage=Namespaces whose meshed pods may call it, whatever their service account
				// +ui:label=Namespaces
				namespaces?: [...=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"]
				// +usage=Networks the caller's address may be in, as CIDR blocks such as 10.0.0.0/8, meshed or not
				// +ui:label=Networks
				networks?: [...=~"^[0-9a-fA-F.:]+/[0-9]{1,3}$"]
			}
			// +usage=Refuse every caller on this port, with no allow-list
			// +ui:advanced
			// +ui:label=Deny All
			deny: *false | bool
			// +usage=Requests a second each replica's proxy lets through, beyond which it answers 429. HTTP traffic only
			// +ui:advanced
			// +ui:label=Rate Limit
			rateLimit?: {
				// +usage=Requests a second from every caller together
				// +ui:label=Total
				total?: int & >=1
				// +usage=Requests a second from each caller identity
				// +ui:label=Per Identity
				perIdentity?: int & >=1
			}
		}]
	}
}
