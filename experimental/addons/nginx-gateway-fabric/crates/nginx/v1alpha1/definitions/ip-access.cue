"ip-access": {
	type:        "trait"
	description: "Lets only the listed client addresses through the component's route, or keeps them out, as ingress-nginx's whitelist-source-range and denylist-source-range did: an NGINX Gateway Fabric AccessPolicy."
	attributes: {
		appliesToWorkloads: ["*"]
		podDisruptive: false
		status: {
			healthPolicy: #"""
				_ancestors: *context.outputs.policy.status.ancestors | []
				_bad: [for a in _ancestors for c in a.conditions if (c.type == "Accepted" || c.type == "Programmed") && c.status != "True" {c}]
				isHealth: len(_ancestors) > 0 && len(_bad) == 0
				"""#
			customStatus: #"""
				import "strings"

				_ancestors: *context.outputs.policy.status.ancestors | []
				_target: context.outputs.policy.spec.targetRefs[0]
				_bad: [for a in _ancestors for c in a.conditions if (c.type == "Accepted" || c.type == "Programmed") && c.status != "True" {
					[if c.message != _|_ if c.message != "" {"\(c.type): \(c.message)"}, "\(c.type): \(c.reason)"][0]
				}]
				message: [
					for m in _bad {m},
					if len(_ancestors) > 0 {"Accepted on \(strings.Join([for a in _ancestors {"\(*a.ancestorRef.kind | "Gateway") \(a.ancestorRef.name)"}], ", "))"},
					"Waiting for NGINX Gateway Fabric: it reports on the policy once \(_target.kind) \(_target.name) is attached to one of its Gateways",
				][0]
				"""#
			details: #"""
				import "strings"

				_target: context.outputs.policy.spec.targetRefs[0]
				route:   "\(_target.kind) \(_target.name)"
				action:  context.outputs.policy.spec.action
				sources: strings.Join([for r in context.outputs.policy.spec.rules {r.source.ipAddress.address}], ",")
				"""#
		}
	}
}

template: {
	// CUE's && doesn't short-circuit, so each list is read only once it is there.
	let Allow = [if parameter.allow != _|_ {len(parameter.allow) > 0}, false][0]
	let Deny = [if parameter.deny != _|_ {len(parameter.deny) > 0}, false][0]
	let Sources = [if Allow {parameter.allow}, if Deny {parameter.deny}, []][0]

	outputs: policy: {
		apiVersion: "gateway.nginx.org/v1alpha1"
		kind:       "AccessPolicy"
		metadata: name: context.name
		spec: {
			targetRefs: [{group: "gateway.networking.k8s.io", kind: parameter.routeKind, name: context.name}]
			action: [if Deny {"Deny"}, "Allow"][0]
			rules: [for i, s in Sources {
				name: "rule-\(i+1)"
				source: {type: "IPAddress", ipAddress: address: s}
			}]
		}
	}

	errs: [
		if Allow if Deny {"give allow or deny, not both: one policy either lets only its addresses in or keeps them out"},
		if !Allow if !Deny {"give the addresses to allow, or those to deny"},
	]

	parameter: {
		// +usage=Client addresses or CIDR ranges let through, such as 10.0.0.0/8; every other client is refused with 403
		// +ui:label=Allow
		// +ui:placeholder=10.0.0.0/8
		allow?: [...=~"^([0-9]{1,3}(\\.[0-9]{1,3}){3}(/[0-9]{1,2})?|[0-9a-fA-F]*:[0-9a-fA-F:.]*(/[0-9]{1,3})?)$"]
		// +usage=Client addresses or CIDR ranges refused with 403, such as 203.0.113.0/24; every other client is let through. In place of allow
		// +ui:label=Deny
		// +ui:placeholder=203.0.113.0/24
		deny?: [...=~"^([0-9]{1,3}(\\.[0-9]{1,3}){3}(/[0-9]{1,2})?|[0-9a-fA-F]*:[0-9a-fA-F:.]*(/[0-9]{1,3})?)$"]
		// +usage=Kind of route gateway-api's trait makes for this component and the policy targets: HTTPRoute (http-route) or GRPCRoute (grpc-route)
		// +ui:advanced
		// +ui:label=Route Kind
		routeKind: *"HTTPRoute" | "GRPCRoute"
	}
}
