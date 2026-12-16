import "vela/test"

_endpoint: {
	definition: "thanos/v1alpha1/endpoint"
	context: {name: "fleet", namespace: "platform"}
}

_svc: {
	_ns:        *"monitoring" | string
	apiVersion: "v1"
	kind:       "Service"
	metadata: {name: "thanos-query", namespace: _ns}
	spec: ports: [{name: "grpc", port: 10901, targetPort: 10901}, {name: "http", port: 9090, targetPort: 9090}]
}

"Query's URL, from the addon's Service": test.#SourceExec & _endpoint & {
	parameter: {}
	resources: [_svc]
	expect: {
		output: {
			url:       "http://thanos-query.monitoring.svc:9090"
			service:   "thanos-query"
			namespace: "monitoring"
			port:      9090
		} @exact()
		calls: "vela/kube": "#Get": [{$params: resource: {kind: "Service", metadata: {name: "thanos-query", namespace: "monitoring"}}}]
	}
}

"in another namespace": test.#SourceExec & _endpoint & {
	parameter: namespace: "observability"
	resources: [_svc & {_ns: "observability"}]
	expect: output: url: "http://thanos-query.observability.svc:9090"
}

"an addon that isn't installed is an error naming the Service": test.#SourceExec & _endpoint & {
	parameter: {}
	resources: []
	expect: error: =~"thanos-query"
}

"a Service of that name without the chart's port is refused": test.#SourceExec & _endpoint & {
	parameter: {}
	resources: [{
		apiVersion: "v1"
		kind:       "Service"
		metadata: {name: "thanos-query", namespace: "monitoring"}
		spec: ports: [{name: "web", port: 80, targetPort: 80}]
	}]
	expect: error: =~"Service monitoring/thanos-query has no http port: is it the thanos addon's\\?"
}
