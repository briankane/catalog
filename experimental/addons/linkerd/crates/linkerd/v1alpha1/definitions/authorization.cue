authorization: {
	type:        "trait"
	description: "Says who may call each of the component's ports: a Linkerd Server per port, allowing only the service accounts, namespaces or networks listed and denying the rest, with paths any caller may use and an optional rate limit on HTTP traffic. Needs the component in the mesh."
	attributes: {
		// Its Servers select pods by the component label, which these kinds put on every pod.
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "jobs.batch", "cronjobs.batch", "rayclusters.ray.io", "rayjobs.ray.io", "rayservices.ray.io"]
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
				_open: {
					p: {...}
					_paths: [for o in *p.openPaths | [] {[if (*o.match | "Exact") == "PathPrefix" {"\(o.path)*"}, o.path][0]}]
					out: [if len(_paths) > 0 {"; any caller may use \((_and & {in: _paths}).out)"}, ""][0]
				}
				_refused: [for p in _ports if context.outputs["rate-limit-\(p.port)"] != _|_ for c in *context.outputs["rate-limit-\(p.port)"].status.conditions | [] if c.type == "Accepted" if c.status == "False" {
					"Port \(p.port)'s rate limit is not accepted: \(*c.reason | "Refused"), \(*c.message | "")"
				}]
				message: [
					if len(_refused) > 0 {_refused[0]},
					strings.Join([for p in _ports {
						[
							if (*p.deny | false) {"Port \(p.port): no caller"},
							"Port \(p.port): \((_callers & {"p": p}).out) may call it\((_limit & {"p": p}).out)\((_open & {"p": p}).out)",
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
		open: *p.openPaths | []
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
			// A Server with routes refuses what no route matches, so the open paths are one route and the rest of the
			// port another. The policies above, on the Server, cover both; the open route alone also takes any caller.
			if len(E.open) > 0 {
				"open-route-\(p.port)": {
					apiVersion: "\(Group)/v1beta3"
					kind:       "HTTPRoute"
					metadata: {name: "\(E.server)-open", namespace: context.namespace}
					spec: {
						parentRefs: [{group: Group, kind: "Server", name: E.server}]
						rules: [{matches: [for o in E.open {path: {type: o.match, value: o.path}}]}]
					}
				}
				"rest-route-\(p.port)": {
					apiVersion: "\(Group)/v1beta3"
					kind:       "HTTPRoute"
					metadata: {name: "\(E.server)-rest", namespace: context.namespace}
					spec: {
						parentRefs: [{group: Group, kind: "Server", name: E.server}]
						rules: [{matches: [{path: {type: "PathPrefix", value: "/"}}]}]
					}
				}
				"open-network-\(p.port)": {
					apiVersion: "\(Group)/v1alpha1"
					kind:       "NetworkAuthentication"
					metadata: {name: "\(E.server)-open", namespace: context.namespace}
					spec: networks: [{cidr: "0.0.0.0/0"}, {cidr: "::/0"}]
				}
				"allow-open-\(p.port)": {
					apiVersion: "\(Group)/v1alpha1"
					kind:       "AuthorizationPolicy"
					metadata: {name: "\(E.server)-open", namespace: context.namespace}
					spec: {
						targetRef: {group: Group, kind: "HTTPRoute", name: "\(E.server)-open"}
						requiredAuthenticationRefs: [{group: Group, kind: "NetworkAuthentication", name: "\(E.server)-open"}]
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
		for p in Ports let E = #Entry & {"p": p} if !p.deny if len(E.identities) == 0 if len(E.networks) == 0 if len(E.open) == 0 {
			"port \(p.port) says neither who may call it nor deny: true. An empty allow-list denies every caller: list them under allow, or set deny to mean it"
		},
		for p in Ports let E = #Entry & {"p": p} if p.deny if len(E.identities)+len(E.networks) > 0 {
			"port \(p.port) has both allow and deny: true, and deny refuses every caller: drop one"
		},
		for p in Ports if p.rateLimit != _|_ if p.protocol == "opaque" || p.protocol == "TLS" {
			"port \(p.port) limits requests, and its protocol is \(p.protocol): a rate limit counts HTTP requests, so set protocol to HTTP/1, HTTP/2, gRPC or unknown"
		},
		for p in Ports let E = #Entry & {"p": p} if p.deny if len(E.open) > 0 {
			"port \(p.port) has openPaths and deny: true, and deny refuses every caller: drop one"
		},
		for p in Ports let E = #Entry & {"p": p} if len(E.open) > 0 if p.protocol == "opaque" || p.protocol == "TLS" {
			"port \(p.port) opens paths, and its protocol is \(p.protocol): a path is HTTP's, so set protocol to HTTP/1, HTTP/2, gRPC or unknown"
		},
		for p in Ports let E = #Entry & {"p": p} for o in E.open if o.path == "/" if o.match == "PathPrefix" {
			"port \(p.port) opens every path with the prefix /, which leaves nothing for allow to guard: drop the port's entry, or allow networks 0.0.0.0/0 and ::/0 if that's meant"
		},
		for p in Ports let E = #Entry & {"p": p} for i, o in E.open if len([for j, q in E.open if j < i if q.path == o.path if q.match == o.match {q}]) > 0 {
			"port \(p.port) opens \(o.path) twice: one entry per path"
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
			// +usage=Paths on this port that any caller may use, from inside the mesh or out, such as a health check from a controller outside it. These paths skip identity and allow altogether: open only what is safe for anyone to call. HTTP traffic only
			// +ui:advanced
			// +ui:label=Open Paths
			// +ui:itemLabel=path
			openPaths?: [...{
				// +usage=The request path, starting with /, with no query
				// +ui:label=Path
				// +ui:placeholder=/-/healthz
				path: =~"^/[^?#\\s]*$"
				// +usage=Exact: this path only. PathPrefix: this path and everything under it, by whole segments
				// +ui:label=Match
				// +ui:optionLabel=Exact:Exact
				// +ui:optionLabel=PathPrefix:Prefix
				match: *"Exact" | "PathPrefix"
			}]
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
