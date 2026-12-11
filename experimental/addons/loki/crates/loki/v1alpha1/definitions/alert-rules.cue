import (
	"encoding/yaml"
	"list"
)

"alert-rules": {
	type:        "component"
	alias:       "Loki Alert Rules"
	description: "LogQL alerts Loki's ruler fires to Alertmanager when a query over the logs holds for a while."
	attributes: {
		workload: {
			definition: {
				apiVersion: "v1"
				kind:       "ConfigMap"
			}
			type: "configmaps"
		}
		status: {
			// A ConfigMap has no status, and nothing in the cluster reports what Loki's ruler loaded.
			healthPolicy: "isHealth: true"
			customStatus: #"""
				_n: len([for a in *context.parameter.alerts | [] {a}])
				message: "\(_n) alerts, loaded by Loki's ruler within a minute and sent to the Alertmanager the loki addon names"
				"""#
			details: #"""
				import "strings"

				alerts: strings.Join([for a in *context.parameter.alerts | [] {a.name}], ",")
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name: context.name
			// The loki addon's rules sidecar loads every ConfigMap with this label, from every namespace.
			labels: loki_rule: "1"
		}
		// The sidecar writes each key as a file in one folder, so the key carries the namespace.
		data: "\(context.namespace)-\(context.name).yaml": yaml.Marshal({groups: [{
			name: context.name
			if parameter.interval != _|_ {interval: parameter.interval}
			rules: [for a in parameter.alerts {
				alert: a.name
				expr:  a.expr
				if a["for"] != _|_ {"for": a["for"]}
				labels: {
					if a.labels != _|_ {a.labels}
					severity: a.severity
				}
				if a.summary != _|_ || a.description != _|_ || a.runbook != _|_ {
					annotations: {
						if a.summary != _|_ {summary: a.summary}
						if a.description != _|_ {description: a.description}
						if a.runbook != _|_ {runbook_url: a.runbook}
					}
				}
			}]
		}]})
	}

	_names: [for a in parameter.alerts {a.name}]
	errs: [
		if len(_names) == 0 {"give at least one alert"},
		for i, n in _names if list.Contains(list.Drop(_names, i+1), n) {"alerts has \(n) twice"},
	]

	parameter: {
		// +usage=Alerts, each fired to Alertmanager while its LogQL query returns anything for longer than for
		// +ui:label=Alerts
		// +ui:rowKey=name
		// +ui:itemLabel=name
		alerts: [...{
			// +usage=The alert's name, as Alertmanager and its receivers show it, such as OrdersPanicking
			// +ui:label=Name
			// +ui:placeholder=OrdersPanicking
			name: =~"^[a-zA-Z_][a-zA-Z0-9_]*$"
			// +usage=The LogQL metric query: the alert fires for each series it returns, such as sum(count_over_time({vector_namespace="shop"} |= "panic" [5m])) > 0
			// +ui:label=Query
			// +ui:type=TextArea
			expr: string & !=""
			// +usage=How long the query must keep returning a series before the alert fires, such as 5m. Default: at once
			// +ui:label=For
			// +ui:placeholder=5m
			"for"?: =~"^[0-9]+(ms|s|m|h|d|w|y)$"
			// +usage=The alert's severity label, which Alertmanager routes commonly match on
			// +ui:label=Severity
			// +ui:optionLabel=critical:Critical
			// +ui:optionLabel=warning:Warning
			// +ui:optionLabel=info:Info
			severity: *"warning" | "critical" | "info"
			// +usage=One line saying what is wrong, for the receiver's title. It may use the alert's labels and its value, as Prometheus alert templates do
			// +ui:label=Summary
			summary?: string
			// +usage=More detail for the receiver's body
			// +ui:advanced
			// +ui:label=Description
			// +ui:type=TextArea
			description?: string
			// +usage=Link to what to do when it fires
			// +ui:advanced
			// +ui:label=Runbook URL
			runbook?: =~"^https?://"
			// +usage=More labels on the alert, beside severity, for routing
			// +ui:advanced
			// +ui:label=Labels
			labels?: [string]: string
		}]
		// +usage=How often Loki runs these rules. Default: its evaluation interval, 1m
		// +ui:advanced
		// +ui:label=Interval
		// +ui:placeholder=1m
		interval?: =~"^[0-9]+(ms|s|m|h)$"
	}
}
