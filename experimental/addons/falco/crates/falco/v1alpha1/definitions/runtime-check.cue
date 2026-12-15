import (
	"encoding/json"
	"list"
	"net"
	"regexp"
	"strconv"
	"strings"
	"vela/builtin"
	"vela/http"
	"vela/kube"
	vt "vela/time"
)

"runtime-check": {
	type:        "workflow-step"
	alias:       "Falco Runtime Check"
	description: "Watches the Application's pods for Falco alerts for a while, from Falcosidekick's counts in Prometheus, then fails the workflow, or warns, when one at or above a priority showed: a soak before promoting. Needs the falco addon's alerts and monitoring, and the prometheus addon."
	annotations: category: "Security"
}

template: {
	app: kube.#Read & {
		$params: value: {
			apiVersion: "core.oam.dev/v1beta1"
			kind:       "Application"
			metadata: {name: context.name, namespace: context.namespace}
		}
	}
	_status: *app.$returns.value.status | {}

	// The namespaces the components run in, from the Application's status.
	_services: [for s in *_status.services | [] if (*parameter.component | s.name) == s.name {s}]
	_namespaces: list.SortStrings([for n, _ in {for s in _services {(*s.namespace | context.namespace): true}} {n}])
	// When this step first ran: alerts count from then.
	_first: [for s in *_status.workflow.steps | [] if s.name == context.stepName if s.firstExecuteTime != _|_ {s.firstExecuteTime}]
	clock: {
		if len(_first) > 0 {
			first: vt.#DateToTimestamp & {$params: date: _first[0]}
		}
	}
	_since: *clock.first.$returns.timestamp | 0

	// Falco's priorities, worst first. Falcosidekick labels an alert's priority_raw with the name in lowercase; its
	// priority label is a number.
	_ranks: ["emergency", "alert", "critical", "error", "warning", "notice", "informational", "debug"]
	_least: [for i, p in _ranks if p == parameter.failOn {i}][0]
	_counted: list.Slice(_ranks, 0, _least+1)

	_where: [if parameter.component != _|_ {"\(context.name)/\(parameter.component)"}, context.name][0]
	_series: "falcosecurity_falcosidekick_falco_events_total{" + strings.Join([
		"vela_app=\"\(context.name)\"",
		if parameter.component != _|_ {"vela_component=\"\(parameter.component)\""},
		"k8s_ns_name=~\"\(strings.Join(_namespaces, "|"))\"",
		"priority_raw=~\"\(strings.Join(list.Reverse(_counted), "|"))\"",
	], ",") + "}"
	// Alerts since the step first ran, per rule and priority: what each counter gained, and the whole of a counter that
	// started since. The empty vector(0) sample carries Prometheus's clock.
	_query: "sum by (rule, priority_raw) (clamp_min(\(_series) - \(_series) @ \(_since), 0) or (\(_series) unless \(_series) @ \(_since))) or vector(0)"
	_base:  strings.TrimSuffix(parameter.prometheusURL, "/")

	alerts: {
		if len(_namespaces) > 0 if _since > 0 {
			query: http.#HTTPDo & {$params: {
				method: "GET"
				url:    "\(_base)/api/v1/query?query=\(net.QueryEscape(_query))"
				request: timeout: "30s"
			}}
		}
	}
	_r: *alerts.query.$returns | {}
	_answered: (*_r.statusCode | 0) == 200
	_body: [if _answered if json.Valid(_r.body) {json.Unmarshal(_r.body)}, {}][0]
	_results: *_body.data.result | []
	_now: [for x in _results if x.metric.rule == _|_ {x.value[0]}, 0][0]

	// The window, in seconds, and how long the step has watched.
	_units: {s: 1, m: 60, h: 3600, d: 86400}
	_window: list.Sum([for m in regexp.FindAllSubmatch("([0-9]+)([smhd])", parameter.window, -1) {strconv.Atoi(m[1]) * _units[m[2]]}])
	_elapsed: strconv.Atoi(strings.Split("\(_now)", ".")[0]) - _since
	_inWords: {
		for k, n in {window: _window, elapsed: _elapsed} {
			(k): [
				if n >= 3600 if mod(n, 3600) == 0 {"\(div(n, 3600))h"},
				if n >= 3600 {"\(div(n, 3600))h\(div(mod(n, 3600), 60))m"},
				if n >= 60 {"\(div(n, 60))m"},
				"\(n)s",
			][0]
		}
	}

	// Only the priorities counted, should Prometheus hand back more.
	_findings: list.Sort([for x in _results if x.metric.rule != _|_
		let N = strconv.Atoi(strings.Split(x.value[1], ".")[0])
		let P = *x.metric.priority_raw | "warning"
		let Rank = [for i, p in _ranks if p == P {i}, len(_ranks)][0]
		if N > 0 if Rank <= _least {
			rule:     x.metric.rule
			priority: strings.ToTitle(P)
			count:    N
			rank:     Rank
		}], {x: {...}, y: {...}, less: x.rank < y.rank || (x.rank == y.rank && x.count > y.count)})
	_total: list.Sum([for f in _findings {f.count}])
	_level: "\(parameter.failOn) or above"

	// The step's result as text, for a notification step to send.
	message: [
		if _total > 0 {
			let Alerts = [if _total == 1 {"alert"}, "alerts"][0]
			"\(_where): \(_total) Falco \(Alerts) at \(_level): " + strings.Join([for f in _findings {"\(f.rule) (\(f.priority)) \(f.count)"}], ", ")
		},
		"\(_where): no Falco alerts at \(_level) in \(_inWords.window)",
	][0]
	// The counts behind the message.
	summary: {
		alerts: _total
		rules: [for f in _findings {rule: f.rule, priority: f.priority, count: f.count}]
	}

	let Outcome = [
		if len(_namespaces) == 0 if parameter.component != _|_ {wait: "Waiting for the Application to report where component \(parameter.component) runs"},
		if len(_namespaces) == 0 {wait: "Waiting for the Application to report where its components run"},
		if _since == 0 {wait: "Waiting for the step's start time"},
		if _r.statusCode == _|_ {wait: "Waiting for Prometheus at \(_base)"},
		if !_answered {wait: "Waiting for Prometheus at \(_base): it answered \(_r.statusCode): \(*_r.body | "")"},
		if _total > 0 if parameter.onFindings == "fail" {fail: message},
		if _elapsed < _window {wait: "Watching \(_where) for Falco alerts at \(_level): \(_inWords.elapsed) of \(_inWords.window)"},
		{done: message},
	][0]

	wait: {
		if Outcome.wait != _|_ {do: builtin.#ConditionalWait & {$params: {continue: false, message: Outcome.wait}}}
	}
	failed: {
		if Outcome.fail != _|_ {do: builtin.#Fail & {$params: message: Outcome.fail}}
	}
	done: {
		if Outcome.done != _|_ {do: builtin.#Message & {$params: message: Outcome.done}}
	}

	parameter: {
		// +usage=How long to watch the Application's pods, from when the step first runs, such as 5m or 1h. The workflow carries on once it passes with no alert at failOn or above
		// +ui:label=Window
		// +ui:type=Duration
		window: *"5m" | =~"^([0-9]+[smhd])+$"
		// +usage=The least Falco priority that counts: an alert at or above it fails the step, or warns with onFindings warn
		// +ui:label=Fail On
		failOn: *"warning" | "notice" | "error" | "critical" | "alert" | "emergency"
		// +usage=What an alert does: fail stops the workflow as soon as one shows; warn lets it carry on after the window, with the alerts in the step's message
		// +ui:label=On Findings
		onFindings: *"fail" | "warn"
		// +usage=The component to watch. Default: every component of the Application
		// +ui:label=Component
		component?: string
		// +usage=The Prometheus that scrapes Falcosidekick, such as the prometheus addon's on the hub. The step runs on the hub, so it reads this one Prometheus for every cluster
		// +ui:label=Prometheus URL
		// +ui:placeholder=http://prometheus-prometheus.monitoring.svc:9090
		prometheusURL: *"http://prometheus-prometheus.monitoring.svc:9090" | =~"^https?://[^\\s]+$"
	}
}
