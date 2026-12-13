"rate-limit": {
	type:        "trait"
	description: "Limits the requests each client sends through the component's route, as ingress-nginx's limit-rps did: an NGINX Gateway Fabric RateLimitPolicy."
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
				_target: context.outputs.policy.spec.targetRefs[0]
				_rule: context.outputs.policy.spec.rateLimit.local.rules[0]
				route: "\(_target.kind) \(_target.name)"
				rate:  _rule.rate
				if _rule.burst != _|_ {burst: "\(_rule.burst)"}
				"""#
		}
	}
}

template: {
	outputs: policy: {
		apiVersion: "gateway.nginx.org/v1alpha1"
		kind:       "RateLimitPolicy"
		metadata: name: context.name
		spec: {
			targetRefs: [{group: "gateway.networking.k8s.io", kind: parameter.routeKind, name: context.name}]
			rateLimit: {
				local: rules: [{
					rate: parameter.rate
					key:  parameter.key
					if parameter.burst != _|_ {burst: parameter.burst}
					if parameter.delay != _|_ {delay: parameter.delay}
					if parameter.noDelay != _|_ if parameter.noDelay {noDelay: true}
					if parameter.zoneSize != _|_ {zoneSize: parameter.zoneSize}
				}]
				if parameter.rejectCode != _|_ {rejectCode: parameter.rejectCode}
				if parameter.dryRun {dryRun: true}
			}
		}
	}

	errs: [
		if parameter.noDelay != _|_ if parameter.delay != _|_ if parameter.noDelay {"give delay or noDelay, not both: noDelay serves the whole burst at once, delay the first requests of it"},
	]

	parameter: {
		// +usage=Requests each client may send, per second or per minute, such as 10r/s or 600r/m: NGINX's limit_req rate
		// +ui:label=Rate
		// +ui:placeholder=10r/s
		rate: =~"^[0-9]+r/[sm]$"
		// +usage=Requests a client may send past the rate before NGINX refuses them, queued and served at the rate. Default: none, so every request past the rate is refused
		// +ui:label=Burst
		burst?: int & >=0
		// +usage=Serve a burst's requests at once rather than spacing them out at the rate
		// +ui:label=No Delay
		noDelay?: bool
		// +usage=Requests of a burst served at once, the rest spaced out at the rate. Default: none of them
		// +ui:advanced
		// +ui:label=Delay
		delay?: int & >=0
		// +usage=What a client is, as an NGINX variable or a mix of them. Default: $binary_remote_addr, the client's address. $http_x_api_key limits per API key
		// +ui:advanced
		// +ui:label=Key
		// +ui:placeholder=$binary_remote_addr
		key: *"$binary_remote_addr" | =~"^(?:[^ \\t\\r\\n;{}#$]+|\\$\\w+)+$"
		// +usage=HTTP status for a refused request, from 400 to 599, such as 429. Default: NGINX's 503
		// +ui:advanced
		// +ui:label=Reject Code
		rejectCode?: int & >=400 & <=599
		// +usage=Log the requests the limit would refuse, without refusing them
		// +ui:advanced
		// +ui:label=Dry Run
		dryRun: *false | bool
		// +usage=Shared memory NGINX keeps clients' state in, in NGINX's units such as 10m. Default: NGINX Gateway Fabric's
		// +ui:advanced
		// +ui:label=Zone Size
		// +ui:placeholder=10m
		zoneSize?: =~"^[0-9]{1,4}(k|m|g)?$"
		// +usage=Kind of route gateway-api's trait makes for this component and the policy targets: HTTPRoute (http-route) or GRPCRoute (grpc-route)
		// +ui:advanced
		// +ui:label=Route Kind
		routeKind: *"HTTPRoute" | "GRPCRoute"
	}
}
