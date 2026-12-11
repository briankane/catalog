import "vela/test"

_scrape: {
	definition: "../crates/prometheus/v1alpha1/definitions/scrape-config"
	context: {name: "databases", namespace: "shop"}
}

"static targets outside the cluster, with their labels": test.#ComponentRender & _scrape & {
	parameter: {targets: ["db-1.example.com:9187", "db-2.example.com:9187"], targetLabels: env: "prod"}
	expect: output: {
		apiVersion: "monitoring.coreos.com/v1alpha1"
		kind:       "ScrapeConfig"
		metadata: name: "databases"
		spec: {
			staticConfigs: [{targets: ["db-1.example.com:9187", "db-2.example.com:9187"], labels: {env: "prod"} @exact()}] @exact()
			metricsPath: "/metrics"
			scheme:      "http"
		} @exact()
	}
}

"basic auth from a Secret, by reference": test.#ComponentRender & _scrape & {
	parameter: {targets: ["db-1.example.com:9187"], basicAuth: secret: "db-exporter"}
	expect: output: spec: {
		basicAuth: {
			username: {name: "db-exporter", key: "username"} @exact()
			password: {name: "db-exporter", key: "password"} @exact()
		} @exact()
		authorization?: _|_
	}
}

"a bearer token from a Secret, over https without verifying, every 1m": test.#ComponentRender & _scrape & {
	parameter: {targets: ["appliance.example.com:443"], scheme: "https", insecureSkipVerify: true, interval: "1m", timeout: "20s", path: "/api/metrics", bearerToken: {secret: "appliance", key: "api-token"}}
	expect: output: spec: {
		authorization: {type: "Bearer", credentials: {name: "appliance", key: "api-token"} @exact()} @exact()
		scheme:         "https"
		tlsConfig: {insecureSkipVerify: true} @exact()
		scrapeInterval: "1m"
		scrapeTimeout:  "20s"
		metricsPath:    "/api/metrics"
	}
}

"refuses basic auth and a bearer token together": test.#ComponentRender & _scrape & {
	parameter: {targets: ["a.example.com:80"], basicAuth: secret: "a", bearerToken: secret: "b"}
	expect: error: =~"give basicAuth or bearerToken, not both"
}

"refuses a target without a port": test.#ComponentRender & _scrape & {
	parameter: targets: ["db-1.example.com"]
	expect: error:      =~"targets"
}

"refuses no targets": test.#ComponentRender & _scrape & {
	parameter: targets: []
	expect: error:      =~"targets"
}

"the status counts the targets": test.#ComponentStatus & _scrape & {
	parameter: targets: ["db-1.example.com:9187", "db-2.example.com:9187"]
	observed: output: status: bindings: [{group: "monitoring.coreos.com", resource: "prometheuses", name: "prometheus-prometheus", namespace: "monitoring", conditions: [{type: "Accepted", status: "True", lastTransitionTime: "2026-12-11T10:00:00Z"}]}]
	expect: {
		healthy: true
		message: "2 targets, scraped by Prometheus monitoring/prometheus-prometheus"
		details: targets: "db-1.example.com:9187,db-2.example.com:9187"
	}
}
