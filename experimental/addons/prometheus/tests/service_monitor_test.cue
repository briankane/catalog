import "vela/test"

_sm: {
	definition: "../crates/prometheus/v1alpha1/definitions/service-monitor"
	context: {name: "orders", namespace: "shop", appName: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "orders"}
}

"a ServiceMonitor on the component's Service, by KubeVela's labels": test.#TraitRender & _sm & {
	parameter: port: "port-8080"
	expect: outputs: monitor: {
		apiVersion: "monitoring.coreos.com/v1"
		kind:       "ServiceMonitor"
		metadata: {name: "orders", labels: team?: _|_}
		spec: {
			selector: matchLabels: {"app.oam.dev/name": "shop", "app.oam.dev/component": "orders"} @exact()
			endpoints: [{port: "port-8080", path: "/metrics", scheme: "http", interval?: _|_, scrapeTimeout?: _|_, tlsConfig?: _|_}] @exact()
		} @exact()
	}
}

"interval, timeout, https without verifying, and labels for a narrowed Prometheus": test.#TraitRender & _sm & {
	parameter: {port: "metrics", path: "/admin/metrics", interval: "15s", timeout: "5s", scheme: "https", insecureSkipVerify: true, monitorLabels: team: "shop"}
	expect: outputs: monitor: {
		metadata: labels: team: "shop"
		spec: endpoints: [{port: "metrics", path: "/admin/metrics", scheme: "https", interval: "15s", scrapeTimeout: "5s", tlsConfig: insecureSkipVerify: true}]
	}
}

"insecureSkipVerify means nothing over http": test.#TraitRender & _sm & {
	parameter: {port: "metrics", insecureSkipVerify: true}
	expect: outputs: monitor: spec: endpoints: [{tlsConfig?: _|_}]
}

"selector replaces the component's labels, for a Service it didn't render": test.#TraitRender & _sm & {
	parameter: {port: "metrics", selector: app: "legacy"}
	expect: outputs: monitor: spec: selector: matchLabels: {app: "legacy"} @exact()
}

"refuses a port given by number, which a ServiceMonitor can't take": test.#TraitRender & _sm & {
	parameter: port: 8080
	expect: error:   =~"port"
}

"refuses a path without its leading slash": test.#TraitRender & _sm & {
	parameter: {port: "metrics", path: "metrics"}
	expect: error: =~"path"
}

_binding: {group: "monitoring.coreos.com", resource: "prometheuses", name: "prometheus-prometheus", namespace: "monitoring", conditions: [...]}
_accepted: _binding & {conditions: [{type: "Accepted", status: "True", reason: "Accepted", lastTransitionTime: "2026-12-11T10:00:00Z"}]}

"healthy once a Prometheus takes it, naming it": test.#TraitStatus & _sm & {
	parameter: port: "port-8080"
	observed: outputs: monitor: status: bindings: [_accepted]
	expect: {
		healthy: true
		message: "Scraped on port port-8080 at /metrics by Prometheus monitoring/prometheus-prometheus"
		details: {port: "port-8080", path: "/metrics", scrapedBy: "monitoring/prometheus-prometheus"}
	}
}

"unhealthy when a Prometheus rejects it, with the reason": test.#TraitStatus & _sm & {
	parameter: {port: "port-8080", interval: "10s", timeout: "30s"}
	observed: outputs: monitor: status: bindings: [_binding & {conditions: [{type: "Accepted", lastTransitionTime: "2026-12-11T10:00:00Z", status: "False", reason: "InvalidConfiguration", message: "scrapeTimeout 30s greater than scrapeInterval 10s"}]}]
	expect: {
		healthy: false
		message: "Rejected by Prometheus monitoring/prometheus-prometheus: scrapeTimeout 30s greater than scrapeInterval 10s"
	}
}

"healthy but says so when no Prometheus reports selecting it": test.#TraitStatus & _sm & {
	parameter: port: "port-8080"
	expect: {
		healthy: true
		message: =~"^No Prometheus reports selecting it: check its labels against the addon's monitorLabels"
		details: scrapedBy: ""
	}
}
