import "vela/test"

_at: {
	definition: "../crates/argo-rollouts/v1alpha1/definitions/analysis-template"
	context: {name: "success-rate", namespace: "prod", appName: "shop"}
}

_promQuery: "sum(rate(http_requests_total{service=\"{{args.service}}\",code!~\"5..\"}[1m])) / sum(rate(http_requests_total{service=\"{{args.service}}\"}[1m]))"

"an AnalysisTemplate measuring a Prometheus query, on the prometheus addon's Prometheus by default": test.#ComponentRender & _at & {
	parameter: {
		args: [{name: "service"}]
		metrics: [{name: "success-rate", interval: "1m", count: 5, successCondition: "result[0] >= 0.95", failureLimit: 1, provider: prometheus: query: _promQuery}]
	}
	expect: output: {
		apiVersion: "argoproj.io/v1alpha1"
		kind:       "AnalysisTemplate"
		metadata: name: "success-rate"
		spec: {
			args: [{name: "service"}] @exact()
			metrics: [{
				name:             "success-rate"
				interval:         "1m"
				count:            5
				successCondition: "result[0] >= 0.95"
				failureLimit:     1
				provider: {
					prometheus: {address: "http://prometheus-prometheus.monitoring.svc:9090", query: _promQuery} @exact()
				}
			}] @exact()
		} @exact()
	}
}

"clusterScoped makes a ClusterAnalysisTemplate, for Rollouts in every namespace": test.#ComponentRender & _at & {
	parameter: {clusterScoped: true, metrics: [{name: "up", successCondition: "result[0] == 1", provider: prometheus: query: "up"}]}
	expect: output: {kind: "ClusterAnalysisTemplate", metadata: name: "success-rate"}
}

"an argument's default, or its value from a Secret": test.#ComponentRender & _at & {
	parameter: {
		args: [{name: "threshold", value: "0.95"}, {name: "token", secret: {name: "probe-token", key: "token"}}]
		metrics: [{name: "up", successCondition: "result[0] == 1", provider: prometheus: query: "up"}]
	}
	expect: output: spec: {
		args: [
			{name: "threshold", value: "0.95"},
			{name: "token", value?: _|_, valueFrom: secretKeyRef: {name: "probe-token", key: "token"}},
		] @exact()
	}
}

"Prometheus elsewhere, with a timeout": test.#ComponentRender & _at & {
	parameter: metrics: [{name: "up", failureCondition: "result[0] < 1", provider: prometheus: {address: "http://thanos-query.observability:9090", query: "up", timeout: 30}}]
	expect: output: spec: metrics: [{failureCondition: "result[0] < 1", successCondition?: _|_, provider: prometheus: {address: "http://thanos-query.observability:9090", timeout: 30}}]
}

"a Datadog query, with the API keys from a Secret in the Application's namespace": test.#ComponentRender & _at & {
	parameter: metrics: [{
		name:             "errors"
		interval:         "5m"
		successCondition: "default(result, 0) < 0.05"
		provider: datadog: {query: "sum:requests.error.rate{service:{{args.service}}}", secret: "datadog-keys"}
	}]
	expect: output: spec: metrics: [{provider: {
		datadog: {
			apiVersion: "v2"
			interval:   "5m"
			query:      "sum:requests.error.rate{service:{{args.service}}}"
			secretRef: {name: "datadog-keys", namespaced: true}
		} @exact()
	}}]
}

"Datadog without a Secret reads the controller's own": test.#ComponentRender & _at & {
	parameter: metrics: [{name: "errors", successCondition: "result < 0.05", provider: datadog: query: "avg:latency{*}"}]
	expect: output: spec: metrics: [{provider: datadog: {secretRef?: _|_, interval?: _|_}}]
}

"a web check reading a JSON field": test.#ComponentRender & _at & {
	parameter: {
		args: [{name: "token", secret: {name: "probe-token", key: "token"}}]
		metrics: [{
			name:             "smoke"
			successCondition: "result == 'ok'"
			provider: web: {url: "https://shop.example.com/healthz", jsonPath: "{$.status}", headers: [{key: "Authorization", value: "Bearer {{args.token}}"}], timeoutSeconds: 10}
		}]
	}
	expect: output: spec: metrics: [{provider: {
		web: {
			url:      "https://shop.example.com/healthz"
			method:   "GET"
			jsonPath: "{$.status}"
			headers: [{key: "Authorization", value: "Bearer {{args.token}}"}]
			timeoutSeconds: 10
		} @exact()
	}}]
}

"refuses a metric with no condition, which would always pass": test.#ComponentRender & _at & {
	parameter: metrics: [{name: "up", provider: prometheus: query: "up"}]
	expect: error: =~"metric up needs a successCondition or a failureCondition"
}

"refuses a metric with two providers": test.#ComponentRender & _at & {
	parameter: metrics: [{name: "up", successCondition: "true", provider: {prometheus: query: "up", web: url: "https://x"}}]
	expect: error: =~"provider"
}

"refuses an argument with both a value and a Secret": test.#ComponentRender & _at & {
	parameter: {
		args: [{name: "token", value: "x", secret: {name: "s", key: "k"}}]
		metrics: [{name: "up", successCondition: "true", provider: prometheus: query: "up"}]
	}
	expect: error: =~"args"
}

"refuses two metrics of one name": test.#ComponentRender & _at & {
	parameter: metrics: [
		{name: "up", successCondition: "true", provider: prometheus: query: "up"},
		{name: "up", successCondition: "true", provider: prometheus: query: "up"},
	]
	expect: error: =~"metric names must be unique: up"
}

"refuses an interval Argo Rollouts can't read": test.#ComponentRender & _at & {
	parameter: metrics: [{name: "up", interval: "every minute", successCondition: "true", provider: prometheus: query: "up"}]
	expect: error: =~"every minute"
}

"healthy once it exists, naming its metrics": test.#ComponentStatus & _at & {
	parameter: metrics: [
		{name: "success-rate", successCondition: "true", provider: prometheus: query: "up"},
		{name: "latency", successCondition: "true", provider: prometheus: query: "up"},
	]
	observed: output: {
		apiVersion: "argoproj.io/v1alpha1"
		kind:       "AnalysisTemplate"
		metadata: name: "success-rate"
		spec: metrics: [{name: "success-rate"}, {name: "latency"}]
	}
	expect: {
		healthy: true
		message: "2 metrics: success-rate, latency"
		details: {kind: "AnalysisTemplate", metrics: "success-rate, latency"}
	}
}
