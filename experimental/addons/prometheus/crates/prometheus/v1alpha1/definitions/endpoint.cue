import "vela/kube"

endpoint: {
	type:        "source"
	alias:       "Prometheus Endpoint"
	description: "The in-cluster URL of the Prometheus, or the Alertmanager, the prometheus addon runs: for an app, KEDA's Prometheus scaler or a Grafana data source to query, read from its Service so a missing install stops the Application before it deploys."
}

template: {
	schema: {
		url:       string
		service:   string
		namespace: string
		port:      int
	}

	// The Service rarely changes: a minute's cache, never served stale, so an uninstalled Prometheus fails the next deploy.
	storage: {
		storageTTL:     "1m"
		onStaleFailure: "fail"
	}

	parameter: {
		// +usage=Which to read: Prometheus, for queries, or Alertmanager, for alerts
		// +ui:label=Target
		// +ui:optionLabel=prometheus:Prometheus
		// +ui:optionLabel=alertmanager:Alertmanager
		target: *"prometheus" | "alertmanager"
		// +usage=The namespace the prometheus addon installed into: its namespace parameter. Default: monitoring
		// +ui:label=Namespace
		// +ui:placeholder=monitoring
		namespace: *"monitoring" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}

	// The addon names the chart's objects prometheus-<what>.
	_service: "prometheus-\(parameter.target)"
	_get: kube.#Get & {
		$params: resource: {
			apiVersion: "v1"
			kind:       "Service"
			metadata: {name: _service, namespace: parameter.namespace}
		}
	}
	// The chart names the web port http-web on both.
	_ports: [for p in *_get.$returns.spec.ports | [] if p.name == "http-web" {p.port}]

	errs: [if len(_ports) == 0 {"Service \(parameter.namespace)/\(_service) has no http-web port: is it the prometheus addon's?"}]

	output: {
		service:   _service
		namespace: parameter.namespace
		port:      [for p in _ports {p}, 0][0]
		url:       "http://\(_service).\(parameter.namespace).svc:\(port)"
	}
}
