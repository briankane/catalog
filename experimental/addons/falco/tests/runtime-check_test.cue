import (
	"encoding/json"
	"vela/test"
)

// _app is the Application shop, its web and worker components in namespace shop, and this step first run at 10:00.
_app: {
	_first: *"2026-12-15T10:00:00Z" | string
	_services: *[{name: "web", namespace: "shop", healthy: true}, {name: "worker", namespace: "shop", healthy: true}] | [...]
	out: {
		apiVersion: "core.oam.dev/v1beta1"
		kind:       "Application"
		metadata: {name: "shop", namespace: "shop"}
		spec: components: []
		status: {
			services: _services
			workflow: {
				startTime:  "2026-12-15T09:59:00Z"
				mode:       "StepByStep-DAG"
				suspend:    false
				terminated: false
				finished:   false
				if _first != "" {
					steps: [{id: "soak1", name: "soak", type: "falco/v1alpha1/runtime-check", phase: "running", firstExecuteTime: _first}]
				}
			}
		}
	}
}

// 10:00:00 UTC, when the step first ran.
_start: 1797328800

// _prom is Prometheus's answer: the clock sample at _now, plus a sample per rule and priority with its count.
// Falcosidekick labels the priority's name priority_raw, lowercase; its priority label is a number.
_prom: {
	_now: *(_start + 360) | number
	_findings: *[] | [...{rule: string, priority: string, n: string}]
	out: {$returns: {statusCode: 200, body: json.Marshal({
		status: "success"
		data: {
			resultType: "vector"
			result: [
				for f in _findings {metric: {rule: f.rule, priority_raw: f.priority}, value: [_now, f.n]},
				{metric: {}, value: [_now, "0"]},
			]
		}
	})
	}}
}

_check: {
	definition: "falco/v1alpha1/runtime-check"
	crds: ["crds/applications.yaml"]
	context: {appName: "shop", namespace: "shop", stepName: "soak"}
}

// The query: alerts at warning or above for shop's pods since the step first ran, plus the clock.
_series: #"falcosecurity_falcosidekick_falco_events_total{vela_app="shop",k8s_ns_name=~"shop",priority_raw=~"warning|error|critical|alert|emergency"}"#
_query:  "sum by (rule, priority_raw) (clamp_min(\(_series) - \(_series) @ \(_start), 0) or (\(_series) unless \(_series) @ \(_start))) or vector(0)"

"succeeds after the window with no alerts, asking Prometheus for shop's alerts since it started": test.#WorkflowStepExec & _check & {
	parameter: {}
	resources: [_app.out]
	mocks: "vela/http": "#HTTPDo": _prom.out
	expect: {
		phase:   "succeeded"
		message: "shop: no Falco alerts at warning or above in 5m"
		calls: "vela/http": "#HTTPDo": [{$params: {
			method: "GET"
			url:    "http://prometheus-prometheus.monitoring.svc:9090/api/v1/query?query=" + _escaped
		}}]
	}
}

// QueryEscape of _query, spelled out so the test checks the URL the step builds rather than building it the same way.
_escaped: "sum+by+%28rule%2C+priority_raw%29+%28clamp_min%28falcosecurity_falcosidekick_falco_events_total%7Bvela_app%3D%22shop%22%2Ck8s_ns_name%3D~%22shop%22%2Cpriority_raw%3D~%22warning%7Cerror%7Ccritical%7Calert%7Cemergency%22%7D+-+falcosecurity_falcosidekick_falco_events_total%7Bvela_app%3D%22shop%22%2Ck8s_ns_name%3D~%22shop%22%2Cpriority_raw%3D~%22warning%7Cerror%7Ccritical%7Calert%7Cemergency%22%7D+%40+1797328800%2C+0%29+or+%28falcosecurity_falcosidekick_falco_events_total%7Bvela_app%3D%22shop%22%2Ck8s_ns_name%3D~%22shop%22%2Cpriority_raw%3D~%22warning%7Cerror%7Ccritical%7Calert%7Cemergency%22%7D+unless+falcosecurity_falcosidekick_falco_events_total%7Bvela_app%3D%22shop%22%2Ck8s_ns_name%3D~%22shop%22%2Cpriority_raw%3D~%22warning%7Cerror%7Ccritical%7Calert%7Cemergency%22%7D+%40+1797328800%29%29+or+vector%280%29"

"watches until the window has passed": test.#WorkflowStepExec & _check & {
	parameter: {}
	resources: [_app.out]
	mocks: "vela/http": "#HTTPDo": (_prom & {_now: _start + 130}).out
	expect: {
		phase:   "running"
		message: "Watching shop for Falco alerts at warning or above: 2m of 5m"
	}
}

"fails as soon as an alert at failOn or above shows, naming the rules worst first": test.#WorkflowStepExec & _check & {
	parameter: {}
	resources: [_app.out]
	mocks: "vela/http": "#HTTPDo": (_prom & {_now: _start + 60, _findings: [
		{rule: "Terminal shell in container", priority: "notice", n: "1"},
		{rule: "Read sensitive file untrusted", priority: "warning", n: "2"},
		{rule: "Drop and execute new binary in container", priority: "critical", n: "1"},
	]}).out
	expect: {
		phase:   "failed"
		message: "shop: 3 Falco alerts at warning or above: Drop and execute new binary in container (Critical) 1, Read sensitive file untrusted (Warning) 2"
	}
}

"warn hands the findings on and succeeds after the window": test.#WorkflowStepExec & _check & {
	parameter: onFindings: "warn"
	resources: [_app.out]
	mocks: "vela/http": "#HTTPDo": (_prom & {_findings: [{rule: "Read sensitive file untrusted", priority: "warning", n: "1"}]}).out
	expect: {
		phase:   "succeeded"
		message: "shop: 1 Falco alert at warning or above: Read sensitive file untrusted (Warning) 1"
	}
}

"failOn, window, component and prometheusURL narrow the query": test.#WorkflowStepExec & _check & {
	parameter: {failOn: "critical", window: "1h30m", component: "web", prometheusURL: "http://prom.example.com:9090/"}
	resources: [_app.out]
	mocks: "vela/http": "#HTTPDo": (_prom & {_now: _start + 5400}).out
	expect: {
		phase:   "succeeded"
		message: "shop/web: no Falco alerts at critical or above in 1h30m"
		calls: "vela/http": "#HTTPDo": [{$params: url: =~#"^http://prom\.example\.com:9090/api/v1/query\?query=.*vela_component%3D%22web%22.*priority_raw%3D~%22critical%7Calert%7Cemergency%22"#}]
	}
}

"components in several namespaces are all watched": test.#WorkflowStepExec & _check & {
	parameter: {}
	resources: [(_app & {_services: [{name: "web", namespace: "shop", healthy: true}, {name: "api", namespace: "shop-api", healthy: true}]}).out]
	mocks: "vela/http": "#HTTPDo": _prom.out
	expect: calls: "vela/http": "#HTTPDo": [{$params: url: =~"k8s_ns_name%3D~%22shop%7Cshop-api%22"}]
}

"waits while Prometheus doesn't answer, saying why": test.#WorkflowStepExec & _check & {
	parameter: {}
	resources: [_app.out]
	mocks: "vela/http": "#HTTPDo": {$returns: {statusCode: 503, body: "service unavailable"}}
	expect: {
		phase:   "running"
		message: "Waiting for Prometheus at http://prometheus-prometheus.monitoring.svc:9090: it answered 503: service unavailable"
	}
}

"waits for the Application to say where its components run": test.#WorkflowStepExec & _check & {
	parameter: {}
	resources: [(_app & {_services: []}).out]
	mocks: "vela/http": "#HTTPDo": _prom.out
	expect: {
		phase:   "running"
		message: "Waiting for the Application to report where its components run"
	}
}

"refuses a window Prometheus can't read": test.#WorkflowStepExec & _check & {
	parameter: window: "five minutes"
	resources: [_app.out]
	mocks: "vela/http": "#HTTPDo": _prom.out
	expect: {phase: "failed", message: =~"^parameter\\.window: "}
}
