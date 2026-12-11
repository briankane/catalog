import "vela/test"

_pm: {
	definition: "../crates/prometheus/v1alpha1/definitions/pod-monitor"
	context: {name: "worker", namespace: "shop", appName: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "worker"}
}

"a PodMonitor on the component's pods, by a port name": test.#TraitRender & _pm & {
	parameter: port: "metrics"
	expect: outputs: monitor: {
		apiVersion: "monitoring.coreos.com/v1"
		kind:       "PodMonitor"
		metadata: name: "worker"
		spec: {
			selector: matchLabels: {"app.oam.dev/component": "worker"} @exact()
			podMetricsEndpoints: [{port: "metrics", path: "/metrics", scheme: "http", portNumber?: _|_, interval?: _|_, tlsConfig?: _|_}] @exact()
		} @exact()
	}
}

"a port number goes in portNumber": test.#TraitRender & _pm & {
	parameter: port: 9090
	expect: outputs: monitor: spec: podMetricsEndpoints: [{portNumber: 9090, port?: _|_}]
}

"refuses a port number out of range": test.#TraitRender & _pm & {
	parameter: port: 70000
	expect: error:   =~"port"
}

"selector replaces the component's label": test.#TraitRender & _pm & {
	parameter: {port: "metrics", selector: app: "batch"}
	expect: outputs: monitor: spec: selector: matchLabels: {app: "batch"} @exact()
}

"the status names a port number too": test.#TraitStatus & _pm & {
	parameter: port: 9090
	observed: outputs: monitor: status: bindings: [{group: "monitoring.coreos.com", resource: "prometheuses", name: "prometheus-prometheus", namespace: "monitoring", conditions: [{type: "Accepted", status: "True", lastTransitionTime: "2026-12-11T10:00:00Z"}]}]
	expect: {
		healthy: true
		message: "Scraped on port 9090 at /metrics by Prometheus monitoring/prometheus-prometheus"
		details: port: "9090"
	}
}
