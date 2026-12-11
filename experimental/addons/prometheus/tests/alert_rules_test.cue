import "vela/test"

_rules: {
	definition: "../crates/prometheus/v1alpha1/definitions/alert-rules"
	context: {name: "orders-alerts", namespace: "shop"}
}

_errorRate: {
	name:     "OrdersErrorRate"
	expr:     "sum(rate(http_requests_total{job=\"orders\",code=~\"5..\"}[5m])) / sum(rate(http_requests_total{job=\"orders\"}[5m])) > 0.05"
	"for":    "10m"
	severity: "critical"
	summary:  "orders is failing {{ $value | humanizePercentage }} of requests"
	runbook:  "https://runbooks.example.com/orders"
}

"alerts and recording rules in one group named for the component": test.#ComponentRender & _rules & {
	parameter: {
		alerts: [_errorRate]
		records: [{name: "job:http_requests:rate5m", expr: "sum by (job) (rate(http_requests_total[5m]))"}]
	}
	expect: output: {
		apiVersion: "monitoring.coreos.com/v1"
		kind:       "PrometheusRule"
		metadata: name: "orders-alerts"
		spec: {
			groups: [{
				name: "orders-alerts"
				rules: [{
					alert:  "OrdersErrorRate"
					expr:   _errorRate.expr
					"for":  "10m"
					labels: {severity: "critical"} @exact()
					annotations: {summary: _errorRate.summary, runbook_url: "https://runbooks.example.com/orders"} @exact()
				}, {
					record: "job:http_requests:rate5m"
					expr:   "sum by (job) (rate(http_requests_total[5m]))"
					labels?: _|_
				}] @exact()
			}] @exact()
		} @exact()
	}
}

"an alert's labels sit beside its severity, which defaults to warning": test.#ComponentRender & _rules & {
	parameter: alerts: [{name: "Slow", expr: "up == 0", labels: team: "shop"}]
	expect: output: spec: groups: [{rules: [{labels: {severity: "warning", team: "shop"} @exact(), annotations?: _|_, "for"?: _|_}]}]
}

"interval and monitorLabels": test.#ComponentRender & _rules & {
	parameter: {alerts: [{name: "Down", expr: "up == 0"}], interval: "1m", monitorLabels: team: "shop"}
	expect: output: {
		metadata: labels: team: "shop"
		spec: groups: [{interval: "1m"}]
	}
}

"refuses an empty rule": test.#ComponentRender & _rules & {
	parameter: {}
	expect: error: =~"give at least one alert or recording rule"
}

"refuses two alerts of one name": test.#ComponentRender & _rules & {
	parameter: alerts: [{name: "Down", expr: "up == 0"}, {name: "Down", expr: "up < 1"}]
	expect: error: =~"alerts has Down twice"
}

"refuses an alert name Prometheus can't take": test.#ComponentRender & _rules & {
	parameter: alerts: [{name: "orders-down", expr: "up == 0"}]
	expect: error: =~"orders-down"
}

"refuses an empty query": test.#ComponentRender & _rules & {
	parameter: alerts: [{name: "Down", expr: ""}]
	expect: error: =~"expr"
}

"the status counts the rules and names the Prometheus that loaded them": test.#ComponentStatus & _rules & {
	parameter: {alerts: [_errorRate], records: [{name: "job:x:rate5m", expr: "x"}]}
	observed: output: status: bindings: [{group: "monitoring.coreos.com", resource: "prometheuses", name: "prometheus-prometheus", namespace: "monitoring", conditions: [{type: "Accepted", status: "True", lastTransitionTime: "2026-12-11T10:00:00Z"}]}]
	expect: {
		healthy: true
		message: "1 alerts, 1 recording rules, loaded by Prometheus monitoring/prometheus-prometheus"
		details: {alerts: "OrdersErrorRate", records: "job:x:rate5m"}
	}
}

"unhealthy when Prometheus can't parse a query": test.#ComponentStatus & _rules & {
	parameter: alerts: [{name: "Down", expr: "up =="}]
	observed: output: status: bindings: [{group: "monitoring.coreos.com", resource: "prometheuses", name: "prometheus-prometheus", namespace: "monitoring", conditions: [{type: "Accepted", status: "False", reason: "InvalidConfiguration", message: "group \"orders-alerts\", rule 1, \"Down\": could not parse expression", lastTransitionTime: "2026-12-11T10:00:00Z"}]}]
	expect: {
		healthy: false
		message: =~"^Rejected by Prometheus monitoring/prometheus-prometheus: group \"orders-alerts\", rule 1, \"Down\": could not parse expression"
	}
}
