import "vela/test"

_rules: {
	definition: "../crates/loki/v1alpha1/definitions/alert-rules"
	context: {name: "orders-logs", namespace: "shop"}
}

_panics: {
	name:     "OrdersPanicking"
	expr:     "sum(count_over_time({vector_namespace=\"shop\"} |= \"panic\" [5m])) > 0"
	"for":    "2m"
	severity: "critical"
	summary:  "orders logged {{ $value }} panics"
	runbook:  "https://runbooks.example.com/orders"
}

"a ConfigMap the rules sidecar loads, its file named for the namespace so two apps never share one": test.#ComponentRender & _rules & {
	parameter: alerts: [_panics]
	expect: output: {
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name: "orders-logs"
			labels: loki_rule: "1"
		}
		// Field order inside the file is CUE's, so each line is checked on its own.
		data: {"shop-orders-logs.yaml": =~"^groups:\n  - name: orders-logs\n    rules:\n" &
			=~"\n      - (for: 2m\n        )?alert: OrdersPanicking\n" &
			=~"\n        expr: sum\\(count_over_time\\(\\{vector_namespace=\"shop\"\\} \\|= \"panic\" \\[5m\\]\\)\\) > 0\n" &
			=~"\n        labels:\n          severity: critical\n" &
			=~"\n          summary: orders logged \\{\\{ \\$value \\}\\} panics\n" &
			=~"\n          runbook_url: https://runbooks.example.com/orders\n"
		} @exact()
	}
}

"an alert's labels sit beside its severity, which defaults to warning; interval sets the group's": test.#ComponentRender & _rules & {
	parameter: {alerts: [{name: "Quiet", expr: "sum(rate({vector_namespace=\"shop\"}[10m])) == 0", labels: team: "shop"}], interval: "1m"}
	expect: output: data: "shop-orders-logs.yaml": =~"  - interval: 1m\n" & =~"\n          team: shop\n" & =~"\n          severity: warning\n"
}

"refuses no alerts": test.#ComponentRender & _rules & {
	parameter: alerts: []
	expect: error: =~"give at least one alert"
}

"refuses an alert named twice": test.#ComponentRender & _rules & {
	parameter: alerts: [{name: "A", expr: "x"}, {name: "A", expr: "y"}]
	expect: error: =~"alerts has A twice"
}

"refuses a for Loki can't read": test.#ComponentRender & _rules & {
	parameter: alerts: [{name: "A", expr: "x", "for": "five minutes"}]
	expect: error: =~"five minutes"
}

"refuses an alert name Prometheus can't take": test.#ComponentRender & _rules & {
	parameter: alerts: [{name: "orders-panic", expr: "x"}]
	expect: error: =~"orders-panic"
}

"healthy once applied, naming the alerts and where they go": test.#ComponentStatus & _rules & {
	parameter: alerts: [_panics, {name: "Quiet", expr: "x"}]
	expect: {
		healthy: true
		message: "2 alerts, loaded by Loki's ruler within a minute and sent to the Alertmanager the loki addon names"
		details: alerts: "OrdersPanicking,Quiet"
	}
}
