"authorization-policy": {
	type:        "trait"
	description: "Says who may reach the component: an Istio AuthorizationPolicy allowing, denying or auditing requests by the caller's service account, namespace or address, and by port, method or path. Enforced at the workload (ztunnel or the sidecar) or, for HTTP rules in ambient mode, at the component's waypoint."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps"]
		podDisruptive: false
		status: {
			// Ambient mode writes ZtunnelAccepted or WaypointAccepted on the policy, and the addon's analysis writes errors;
			// sidecar mode writes no status of its own. A policy accepted with rules dropped is True with reason
			// UnsupportedValue, so that reason counts as refused too.
			healthPolicy: #"""
				_status: *context.outputs."authorization-policy".status | {}
				_refused: [for c in *_status.conditions | [] if (c.type == "ZtunnelAccepted" || c.type == "WaypointAccepted") if c.status == "False" || (*c.reason | "") == "UnsupportedValue" {c}]
				_errors: [for m in *_status.validationMessages | [] if m.level == "ERROR" {m}]
				isHealth: len(_refused) == 0 && len(_errors) == 0
				"""#
			customStatus: #"""
				_policy: context.outputs."authorization-policy"
				_status: *_policy.status | {}
				_conditions: *_status.conditions | []
				_errors: [for m in *_status.validationMessages | [] if m.level == "ERROR" {m}]
				_action: *_policy.spec.action | "ALLOW"
				_of: {
					t: string
					out: [for c in _conditions if c.type == t {c}]
				}
				_refused: {
					c: {...}
					out: c.status == "False" || (*c.reason | "") == "UnsupportedValue"
				}
				_ztunnel: (_of & {t: "ZtunnelAccepted"}).out
				_waypoint: (_of & {t: "WaypointAccepted"}).out
				message: [
					if len(_ztunnel) > 0 if (_refused & {c: _ztunnel[0]}).out {"Not enforced by ztunnel: \(_ztunnel[0].message) Set at to waypoint, with a waypoint for the component"},
					if len(_waypoint) > 0 if (_refused & {c: _waypoint[0]}).out {"Not accepted by a waypoint: \(_waypoint[0].message). Give the component a waypoint with the mesh trait"},
					if len(_errors) > 0 {"Istio's analysis: \(_errors[0].type.code) \(_errors[0].type.name)"},
					if len(_ztunnel) > 0 {"\(_action) policy enforced by ztunnel"},
					if len(_waypoint) > 0 {"\(_action) policy enforced by the waypoint (\(_waypoint[0].message))"},
					"\(_action) policy applied (sidecars report no enforcement status)",
				][0]
				"""#
			details: #"""
				action: *context.outputs."authorization-policy".spec.action | "ALLOW"
				at: [if context.outputs."authorization-policy".spec.targetRefs != _|_ {"waypoint"}, "workload"][0]
				"""#
		}
	}
}

template: {
	outputs: "authorization-policy": {
		apiVersion: "security.istio.io/v1"
		kind:       "AuthorizationPolicy"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			// ztunnel and sidecars enforce at the pods; a waypoint, at the Service it serves.
			if parameter.at == "workload" {selector: matchLabels: "app.oam.dev/component": context.name}
			if parameter.at == "waypoint" {targetRefs: [{kind: "Service", group: "", name: context.name}]}

			// An ALLOW policy with no rules denies every request, which denyAll asks for.
			if !parameter.denyAll {
				action: parameter.action
				rules: [for r in parameter.rules {
					if r.from != _|_ {
						from: [{source: {
							if r.from.serviceAccounts != _|_ {principals: [for a in r.from.serviceAccounts {"*/ns/\(*a.namespace | context.namespace)/sa/\(a.name)"}]}
							if r.from.namespaces != _|_ {namespaces: r.from.namespaces}
							if r.from.ipBlocks != _|_ {ipBlocks: r.from.ipBlocks}
						}}]
					}
					if r.to != _|_ {
						to: [{operation: {
							if r.to.ports != _|_ {ports: [for p in r.to.ports {"\(p)"}]}
							if r.to.methods != _|_ {methods: r.to.methods}
							if r.to.paths != _|_ {paths: r.to.paths}
						}}]
					}
				}]
			}
		}
	}

	errs: [
		if !parameter.denyAll if parameter.action == "ALLOW" if len(parameter.rules) == 0 {"an ALLOW policy with no rules denies every request: add rules, or set denyAll to mean it"},
		if parameter.denyAll if len(parameter.rules) > 0 {"denyAll takes no rules: it denies every request"},
		for i, r in parameter.rules if r.from == _|_ if r.to == _|_ {"rule \(i+1) has neither from nor to, so it matches every request: say who or what it allows"},
	]

	parameter: {
		// +usage=What a request matching a rule gets. ALLOW: let through, and everything else not allowed by another policy is denied. DENY: refused, ahead of any ALLOW. AUDIT: logged, nothing else
		// +ui:label=Action
		// +ui:optionLabel=ALLOW:Allow
		// +ui:optionLabel=DENY:Deny
		// +ui:optionLabel=AUDIT:Audit
		action: *"ALLOW" | "DENY" | "AUDIT"
		// +usage=Rules, any one of which a request must match. Within a rule, from and to must both match
		// +ui:label=Rules
		rules: *[] | [...{
			// +usage=Who the request comes from: any of the service accounts, namespaces or addresses listed. Needs mutual TLS for accounts and namespaces, as the mesh gives
			// +ui:label=From
			from?: {
				// +usage=Service accounts the caller runs as
				// +ui:label=Service Accounts
				// +ui:itemLabel=name
				serviceAccounts?: [...{
					// +usage=Service account name
					// +ui:label=Name
					name: string
					// +usage=Its namespace. Default: the component's
					// +ui:label=Namespace
					namespace?: string
				}]
				// +usage=Namespaces the caller runs in
				// +ui:label=Namespaces
				namespaces?: [...string]
				// +usage=Addresses or CIDR blocks the request comes from, such as 10.0.0.0/8
				// +ui:label=IP Blocks
				ipBlocks?: [...string]
			}
			// +usage=What the request asks for: any of the ports, and for HTTP any of the methods and paths. HTTP methods and paths need a sidecar, or a waypoint in ambient mode
			// +ui:label=To
			to?: {
				// +usage=Ports on the component
				// +ui:label=Ports
				ports?: [...int & >=1 & <=65535]
				// +usage=HTTP methods, such as GET
				// +ui:label=Methods
				methods?: [...string]
				// +usage=HTTP paths, exact or with a * prefix or suffix, such as /api/*
				// +ui:label=Paths
				paths?: [...string]
			}
		}]
		// +usage=Where the policy is enforced. workload: at the pods, by ztunnel in ambient mode or by the sidecar; ztunnel enforces only who and which port. waypoint: at the component's waypoint, for HTTP methods and paths in ambient mode; the mesh trait gives the component its waypoint
		// +ui:label=Enforce At
		// +ui:optionLabel=workload:Workload
		// +ui:optionLabel=waypoint:Waypoint
		at: *"workload" | "waypoint"
		// +usage=Deny every request to the component, with no rules
		// +ui:advanced
		// +ui:label=Deny All
		denyAll: *false | bool
	}
}
