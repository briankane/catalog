"route-settings": {
	type:        "trait"
	description: "Sets how NGINX handles the component's route: request body size and timeout, and the timeouts and buffering towards the component, as ingress-nginx's proxy-body-size and proxy-*-timeout annotations did. NGINX Gateway Fabric ClientSettingsPolicy and ProxySettingsPolicy."
	attributes: {
		appliesToWorkloads: ["*"]
		podDisruptive: false
		status: {
			healthPolicy: #"""
				_policies: [for k in ["client", "proxy"] if context.outputs[k] != _|_ {context.outputs[k]}]
				_waiting: [for p in _policies if len(*p.status.ancestors | []) == 0 {p}]
				_bad: [for p in _policies for a in *p.status.ancestors | [] for c in a.conditions if (c.type == "Accepted" || c.type == "Programmed") && c.status != "True" {c}]
				isHealth: len(_waiting) == 0 && len(_bad) == 0
				"""#
			customStatus: #"""
				import (
					"list"
					"strings"
				)

				_policies: [for k in ["client", "proxy"] if context.outputs[k] != _|_ {context.outputs[k]}]
				_waiting: [for p in _policies if len(*p.status.ancestors | []) == 0 {p}]
				_bad: [for p in _policies for a in *p.status.ancestors | [] for c in a.conditions if (c.type == "Accepted" || c.type == "Programmed") && c.status != "True" {
					[if c.message != _|_ if c.message != "" {"\(p.kind) \(c.type): \(c.message)"}, "\(p.kind) \(c.type): \(c.reason)"][0]
				}]
				_target: [for p in _policies if p.kind == "ClientSettingsPolicy" {p.spec.targetRef}, for p in _policies {p.spec.targetRefs[0]}][0]
				_ancestors: [for p in _policies for a in *p.status.ancestors | [] {"\(*a.ancestorRef.kind | "Gateway") \(a.ancestorRef.name)"}]
				message: [
					for m in _bad {m},
					if len(_waiting) > 0 {"Waiting for NGINX Gateway Fabric: it reports on the policy once \(_target.kind) \(_target.name) is attached to one of its Gateways"},
					"Accepted on \(strings.Join([for i, a in _ancestors if !list.Contains(list.Slice(_ancestors, 0, i), a) {a}], ", "))",
				][0]
				"""#
			details: #"""
				_client: *context.outputs.client.spec | {}
				_proxy: *context.outputs.proxy.spec | {}
				_body: *_client.body | {}
				_timeout: *_proxy.timeout | {}
				_target: [if _client.targetRef != _|_ {_client.targetRef}, _proxy.targetRefs[0]][0]
				route: "\(_target.kind) \(_target.name)"
				if _body.maxSize != _|_ {maxBodySize: _body.maxSize}
				if _body.bufferSize != _|_ {bodyBufferSize: _body.bufferSize}
				if _body.timeout != _|_ {bodyTimeout: _body.timeout}
				if _timeout.connect != _|_ {connectTimeout: _timeout.connect}
				if _timeout.read != _|_ {readTimeout: _timeout.read}
				if _timeout.send != _|_ {sendTimeout: _timeout.send}
				if _proxy.buffering != _|_ {buffering: [if _proxy.buffering.disable {"off"}, "on"][0]}
				"""#
		}
	}
}

template: {
	let Target = {group: "gateway.networking.k8s.io", kind: parameter.routeKind, name: context.name}
	let Client = parameter.maxBodySize != _|_ || parameter.bodyBufferSize != _|_ || parameter.bodyTimeout != _|_
	let Proxy = parameter.connectTimeout != _|_ || parameter.readTimeout != _|_ || parameter.sendTimeout != _|_ || parameter.buffering != _|_

	outputs: {
		if Client {
			client: {
				apiVersion: "gateway.nginx.org/v1alpha1"
				kind:       "ClientSettingsPolicy"
				metadata: name: context.name
				spec: {
					targetRef: Target
					body: {
						if parameter.maxBodySize != _|_ {maxSize: parameter.maxBodySize}
						if parameter.bodyBufferSize != _|_ {bufferSize: parameter.bodyBufferSize}
						if parameter.bodyTimeout != _|_ {timeout: parameter.bodyTimeout}
					}
				}
			}
		}
		if Proxy {
			proxy: {
				apiVersion: "gateway.nginx.org/v1alpha1"
				kind:       "ProxySettingsPolicy"
				metadata: name: context.name
				spec: {
					targetRefs: [Target]
					if parameter.connectTimeout != _|_ || parameter.readTimeout != _|_ || parameter.sendTimeout != _|_ {
						timeout: {
							if parameter.connectTimeout != _|_ {connect: parameter.connectTimeout}
							if parameter.readTimeout != _|_ {read: parameter.readTimeout}
							if parameter.sendTimeout != _|_ {send: parameter.sendTimeout}
						}
					}
					if parameter.buffering != _|_ {buffering: disable: !parameter.buffering}
				}
			}
		}
	}

	errs: [
		if !Client if !Proxy {"set at least one of maxBodySize, bodyBufferSize, bodyTimeout, connectTimeout, readTimeout, sendTimeout or buffering"},
	]

	parameter: {
		// +usage=Largest request body NGINX takes, in NGINX's units such as 10m or 512k; a bigger one is refused with 413. 0 lifts the limit. Default: NGINX's 1m
		// +ui:label=Max Body Size
		// +ui:placeholder=10m
		maxBodySize?: =~"^[0-9]{1,4}(k|m|g)?$"
		// +usage=Memory NGINX reads a request body into before it spills to a file, in NGINX's units such as 16k
		// +ui:advanced
		// +ui:label=Body Buffer Size
		// +ui:placeholder=16k
		bodyBufferSize?: =~"^[0-9]{1,4}(k|m|g)?$"
		// +usage=How long NGINX waits between two reads of a request body, in NGINX's units such as 60s or 2m. Default: 60s
		// +ui:advanced
		// +ui:label=Body Timeout
		// +ui:placeholder=60s
		bodyTimeout?: =~"^[0-9]{1,4}(ms|s|m|h)?$"
		// +usage=How long NGINX waits to connect to the component, in NGINX's units such as 5s. Default: 60s
		// +ui:label=Connect Timeout
		// +ui:placeholder=5s
		connectTimeout?: =~"^[0-9]{1,4}(ms|s|m|h)?$"
		// +usage=How long NGINX waits between two reads of the component's response, such as 120s; past it the client gets 504. Default: 60s
		// +ui:label=Read Timeout
		// +ui:placeholder=120s
		readTimeout?: =~"^[0-9]{1,4}(ms|s|m|h)?$"
		// +usage=How long NGINX waits between two writes of the request to the component, such as 120s. Default: 60s
		// +ui:label=Send Timeout
		// +ui:placeholder=120s
		sendTimeout?: =~"^[0-9]{1,4}(ms|s|m|h)?$"
		// +usage=Buffer the component's responses in NGINX. Off streams them to the client as they come, for server-sent events and long downloads. Default: on, as NGINX's
		// +ui:advanced
		// +ui:label=Buffering
		buffering?: bool
		// +usage=Kind of route gateway-api's trait makes for this component and the policies target: HTTPRoute (http-route) or GRPCRoute (grpc-route)
		// +ui:advanced
		// +ui:label=Route Kind
		routeKind: *"HTTPRoute" | "GRPCRoute"
	}
}
