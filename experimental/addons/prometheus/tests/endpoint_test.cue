import "vela/test"

_endpoint: {
	definition: "prometheus/v1alpha1/endpoint"
	context: {name: "metrics", namespace: "shop"}
}

_svc: {
	_name: string
	_port: int
	_ns:   *"monitoring" | string
	apiVersion: "v1"
	kind:       "Service"
	metadata: {name: _name, namespace: _ns}
	spec: ports: [{name: "http-web", port: _port, targetPort: _port}, {name: "reloader-web", port: 8080, targetPort: 8080}]
}

"the Prometheus URL, from the addon's Service": test.#SourceExec & _endpoint & {
	parameter: {}
	resources: [_svc & {_name: "prometheus-prometheus", _port: 9090}]
	expect: {
		output: {
			url:       "http://prometheus-prometheus.monitoring.svc:9090"
			service:   "prometheus-prometheus"
			namespace: "monitoring"
			port:      9090
		} @exact()
		calls: "vela/kube": "#Get": [{$params: resource: {kind: "Service", metadata: {name: "prometheus-prometheus", namespace: "monitoring"}}}]
	}
}

"Alertmanager's URL, in another namespace": test.#SourceExec & _endpoint & {
	parameter: {target: "alertmanager", namespace: "observability"}
	resources: [_svc & {_name: "prometheus-alertmanager", _port: 9093, _ns: "observability"}]
	expect: output: url: "http://prometheus-alertmanager.observability.svc:9093"
}

"an addon that isn't installed is an error naming the Service": test.#SourceExec & _endpoint & {
	parameter: {}
	resources: []
	expect: error: =~"prometheus-prometheus"
}

"a Service of that name without the chart's port is refused": test.#SourceExec & _endpoint & {
	parameter: {}
	resources: [{
		apiVersion: "v1"
		kind:       "Service"
		metadata: {name: "prometheus-prometheus", namespace: "monitoring"}
		spec: ports: [{name: "web", port: 80, targetPort: 80}]
	}]
	expect: error: =~"Service monitoring/prometheus-prometheus has no http-web port: is it the prometheus addon's\\?"
}
