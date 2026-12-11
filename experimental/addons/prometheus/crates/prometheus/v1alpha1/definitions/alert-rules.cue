import "list"

"alert-rules": {
	type:        "component"
	alias:       "Prometheus Alert Rules"
	description: "A PrometheusRule: alerts Prometheus fires to Alertmanager when a query holds for a while, and recording rules that keep a query's result as a new series."
	attributes: {
		workload: {
			definition: {
				apiVersion: "monitoring.coreos.com/v1"
				kind:       "PrometheusRule"
			}
			type: "prometheusrules.monitoring.coreos.com"
		}
		status: {
			// With the operator's StatusForConfigurationResources gate, each Prometheus selecting the rule reports
			// whether it took it, refusing one with a query it can't parse.
			healthPolicy: #"""
				isHealth: len([for b in *context.output.status.bindings | [] for c in *b.conditions | [] if c.type == "Accepted" && c.status == "False" {c}]) == 0
				"""#
			customStatus: #"""
				import "strings"

				_kinds: {prometheuses: "Prometheus", prometheusagents: "PrometheusAgent", alertmanagers: "Alertmanager", thanosrulers: "ThanosRuler"}
				_b: *context.output.status.bindings | []
				_by: [for b in _b for c in *b.conditions | [] if c.type == "Accepted" {
					who:      "\(*_kinds[b.resource] | b.resource) \(b.namespace)/\(b.name)"
					accepted: c.status == "True"
					why: [if c.message != _|_ {c.message}, if c.reason != _|_ {c.reason}, ""][0]
				}]
				_no: [for x in _by if !x.accepted {"\(x.who): \(x.why)"}]
				_yes: [for x in _by if x.accepted {x.who}]
				_rules: [for g in *context.output.spec.groups | [] for r in *g.rules | [] {r}]
				_alerts: len([for r in _rules if r.alert != _|_ {r}])
				_records: len(_rules) - _alerts
				message: [
					if len(_no) > 0 {"Rejected by \(strings.Join(_no, "; "))"},
					if len(_yes) > 0 {"\(_alerts) alerts, \(_records) recording rules, loaded by \(strings.Join(_yes, ", "))"},
					"\(_alerts) alerts, \(_records) recording rules. No Prometheus reports selecting it: check its labels against the addon's monitorLabels, or that the operator runs with StatusForConfigurationResources",
				][0]
				"""#
			details: #"""
				import "strings"

				$rules: [for g in *context.output.spec.groups | [] for r in *g.rules | [] {r}]
				alerts: strings.Join([for r in $rules if r.alert != _|_ {r.alert}], ",")
				records: strings.Join([for r in $rules if r.record != _|_ {r.record}], ",")
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "monitoring.coreos.com/v1"
		kind:       "PrometheusRule"
		metadata: {
			name: context.name
			if parameter.monitorLabels != _|_ {labels: parameter.monitorLabels}
		}
		spec: groups: [{
			name: context.name
			if parameter.interval != _|_ {interval: parameter.interval}
			rules: [
				for a in *parameter.alerts | [] {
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
				},
				for r in *parameter.records | [] {
					record: r.name
					expr:   r.expr
					if r.labels != _|_ {labels: r.labels}
				},
			]
		}]
	}

	_alertNames: [for a in *parameter.alerts | [] {a.name}]
	_recordNames: [for r in *parameter.records | [] {r.name}]
	errs: [
		if len(_alertNames) + len(_recordNames) == 0 {"give at least one alert or recording rule"},
		for i, n in _alertNames if list.Contains(list.Drop(_alertNames, i+1), n) {"alerts has \(n) twice"},
		for i, n in _recordNames if list.Contains(list.Drop(_recordNames, i+1), n) {"records has \(n) twice"},
	]

	parameter: {
		// +usage=Alerts, each fired to Alertmanager while its query returns anything for longer than for
		// +ui:label=Alerts
		// +ui:rowKey=name
		// +ui:itemLabel=name
		alerts?: [...{
			// +usage=The alert's name, as Alertmanager and its receivers show it, such as HighErrorRate
			// +ui:label=Name
			// +ui:placeholder=HighErrorRate
			name: =~"^[a-zA-Z_][a-zA-Z0-9_]*$"
			// +usage=The PromQL query: the alert fires for each series it returns
			// +ui:label=Query
			// +ui:type=TextArea
			// +ui:placeholder=sum(rate(http_requests_total{code=~"5.."}[5m])) / sum(rate(http_requests_total[5m])) > 0.05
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
			// +usage=One line saying what is wrong, for the receiver's title. It may use {{ $labels.severity }}, any other label, and {{ $value }}
			// +ui:label=Summary
			summary?: string
			// +usage=More detail for the receiver's body. It may use {{ $labels.severity }}, any other label, and {{ $value }}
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
		// +usage=Recording rules, each keeping a query's result as a new series, so dashboards and alerts read it cheaply
		// +ui:advanced
		// +ui:label=Recording Rules
		// +ui:rowKey=name
		// +ui:itemLabel=name
		records?: [...{
			// +usage=The new series' name, by convention level:metric:operations, such as job:http_requests:rate5m
			// +ui:label=Name
			// +ui:placeholder=job:http_requests:rate5m
			name: =~"^[a-zA-Z_:][a-zA-Z0-9_:]*$"
			// +usage=The PromQL query whose result it keeps
			// +ui:label=Query
			// +ui:type=TextArea
			expr: string & !=""
			// +usage=Labels added to the new series
			// +ui:label=Labels
			labels?: [string]: string
		}]
		// +usage=How often Prometheus runs these rules. Default: its evaluation interval, 30s with the addon
		// +ui:advanced
		// +ui:label=Interval
		// +ui:placeholder=1m
		interval?: =~"^[0-9]+(ms|s|m|h)$"
		// +usage=Labels on the PrometheusRule, for a Prometheus that picks up only rules carrying them: the prometheus addon's monitorLabels
		// +ui:advanced
		// +ui:label=Monitor Labels
		monitorLabels?: [string]: string
	}
}
