import "vela/kube"

endpoint: {
	type:        "source"
	alias:       "Thanos Endpoint"
	description: "The in-cluster URL of the Thanos Query the thanos addon runs on the hub, a Prometheus API across every cluster: for an app on the hub, a Grafana data source or KEDA's Prometheus scaler to query, read from its Service so a missing install stops the Application before it deploys."
}

template: {
	schema: {
		url:       string
		service:   string
		namespace: string
		port:      int
	}

	// The Service rarely changes: a minute's cache, never served stale, so an uninstalled Thanos fails the next deploy.
	storage: {
		storageTTL:     "1m"
		onStaleFailure: "fail"
	}

	parameter: {
		// +usage=The namespace the thanos addon installed into: its namespace parameter. Default: monitoring
		// +ui:label=Namespace
		// +ui:placeholder=monitoring
		namespace: *"monitoring" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}

	// The addon names Query's Service thanos-query.
	_service: "thanos-query"
	_get: kube.#Get & {
		$params: resource: {
			apiVersion: "v1"
			kind:       "Service"
			metadata: {name: _service, namespace: parameter.namespace}
		}
	}
	// The chart names Query's HTTP port http.
	_ports: [for p in *_get.$returns.spec.ports | [] if p.name == "http" {p.port}]

	errs: [if len(_ports) == 0 {"Service \(parameter.namespace)/\(_service) has no http port: is it the thanos addon's?"}]

	output: {
		service:   _service
		namespace: parameter.namespace
		port:      [for p in _ports {p}, 0][0]
		url:       "http://\(_service).\(parameter.namespace).svc:\(port)"
	}
}
