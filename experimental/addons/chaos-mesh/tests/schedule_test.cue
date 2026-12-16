import "vela/test"

// The trait on component web of Application shop, namespace shop.
_sched: {
	definition: "chaos-mesh/v1alpha1/schedule"
	context: {name: "web", appName: "shop", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "web", spec: template: spec: containers: [{name: "web", image: "nginx"}]}
}

// The selector every run gets: the component's own pods in its own namespace.
_mine: {namespaces: ["shop"], labelSelectors: {"app.oam.dev/name": "shop", "app.oam.dev/component": "web"} @exact()}

"kills one of the component's pods on the schedule, forbidding overlap and keeping three runs": test.#TraitRender & _sched & {
	parameter: {schedule: "0 10 * * 1-5", fault: pod: {}}
	expect: outputs: schedule: {
		apiVersion: "chaos-mesh.org/v1alpha1"
		kind:       "Schedule"
		metadata: {
			name:      "web-chaos"
			namespace: "shop"
			annotations: "experiment.chaos-mesh.org/pause": "false"
		}
		spec: {
			schedule:          "0 10 * * 1-5"
			type:              "PodChaos"
			concurrencyPolicy: "Forbid"
			historyLimit:      3
			podChaos: {action: "pod-kill", selector: _mine, mode: "one"} @exact()
		} @exact()
	}
}

"pod failure lasts its duration": test.#TraitRender & _sched & {
	parameter: {schedule: "@every 2m", fault: pod: action: "pod-failure", duration: "30s", mode: "fixed", value: 1}
	expect: outputs: schedule: spec: {
		podChaos: {action: "pod-failure", selector: _mine, mode: "fixed", value: "1", duration: "30s"} @exact()
	}
}

"network delay to the component, with labels narrowing it": test.#TraitRender & _sched & {
	parameter: {
		schedule: "*/30 * * * *"
		fault: network: {action: "delay", delay: latency: "100ms"}
		labels: track: "canary"
		mode:     "all"
		duration: "5m"
	}
	expect: outputs: schedule: spec: {
		type: "NetworkChaos"
		networkChaos: {
			action:    "delay"
			direction: "to"
			delay: latency: "100ms"
			selector: {namespaces: ["shop"], labelSelectors: {"app.oam.dev/name": "shop", "app.oam.dev/component": "web", track: "canary"} @exact()}
			mode:     "all"
			duration: "5m"
		} @exact()
	}
}

"stress and http faults go in their own fields": test.#TraitRender & _sched & {
	parameter: {schedule: "@hourly", fault: stress: cpu: load: 50}
	expect: outputs: schedule: spec: {type: "StressChaos", stressChaos: stressors: cpu: {workers: 1, load: 50}}
}

"http aborts on a schedule": test.#TraitRender & _sched & {
	parameter: {schedule: "@daily", fault: http: port: 8000}
	expect: outputs: schedule: spec: {type: "HTTPChaos", httpChaos: {target: "Request", port: 8000, path: "*", abort: true}}
}

"custom faults keep the component's selector": test.#TraitRender & _sched & {
	parameter: {schedule: "@daily", fault: custom: {kind: "TimeChaos", spec: timeOffset: "-10m"}}
	expect: outputs: schedule: spec: {type: "TimeChaos", timeChaos: {timeOffset: "-10m", selector: _mine, mode: "one", duration: "1m"} @exact()}
}

"paused stops new runs and keeps the Schedule": test.#TraitRender & _sched & {
	parameter: {schedule: "0 10 * * 1-5", fault: pod: {}, paused: true}
	expect: outputs: schedule: metadata: annotations: "experiment.chaos-mesh.org/pause": "true"
}

"concurrency, history and a starting deadline": test.#TraitRender & _sched & {
	parameter: {schedule: "0 10 * * 1-5", fault: pod: {}, concurrencyPolicy: "Allow", historyLimit: 10, startingDeadlineSeconds: 300}
	expect: outputs: schedule: spec: {concurrencyPolicy: "Allow", historyLimit: 10, startingDeadlineSeconds: 300}
}

"refuses labels naming another component": test.#TraitRender & _sched & {
	parameter: {schedule: "@daily", fault: pod: {}, labels: "app.oam.dev/component": "db"}
	expect: error: =~"labels can't set app.oam.dev/component: the trait always targets this component's pods"
}

"refuses a custom spec with its own selector": test.#TraitRender & _sched & {
	parameter: {schedule: "@daily", fault: custom: {kind: "DNSChaos", spec: {action: "error", selector: namespaces: ["payments"]}}}
	expect: error: =~"custom.spec can't set selector: the trait always targets this component's pods in its own namespace"
}

"refuses a mode that needs a value without one": test.#TraitRender & _sched & {
	parameter: {schedule: "@daily", fault: pod: {}, mode: "fixed-percent"}
	expect: error: =~"mode fixed-percent needs value"
}

"refuses a schedule cron can't read": test.#TraitRender & _sched & {
	parameter: {schedule: "every morning", fault: pod: {}}
	expect: error: =~"schedule"
}

_live: {
	_paused: *"false" | string
	_status: {...}
	out: {
		apiVersion: "chaos-mesh.org/v1alpha1"
		kind:       "Schedule"
		metadata: {name: "web-chaos", namespace: "shop", annotations: "experiment.chaos-mesh.org/pause": _paused}
		spec: {schedule: "0 10 * * 1-5", type: "PodChaos"}
		status: _status
	}
}

"healthy before the first run, saying when it runs": test.#TraitStatus & _sched & {
	parameter: {schedule: "0 10 * * 1-5", fault: pod: {}}
	observed: outputs: schedule: _live.out
	expect: {
		healthy: true
		message: "On 0 10 * * 1-5, not run yet"
		details: {schedule: "0 10 * * 1-5", paused: "false", lastRun: "", running: "0"}
	}
}

"says when it last ran and what is running": test.#TraitStatus & _sched & {
	parameter: {schedule: "0 10 * * 1-5", fault: pod: {}}
	observed: outputs: schedule: (_live & {_status: {time: "2026-12-16T10:00:00Z", active: [{kind: "PodChaos", name: "web-chaos-x7k2p", namespace: "shop"}]}}).out
	expect: {
		healthy: true
		message: "On 0 10 * * 1-5, last ran 2026-12-16T10:00:00Z, 1 running"
		details: {lastRun: "2026-12-16T10:00:00Z", running: "1"}
	}
}

"says it is paused": test.#TraitStatus & _sched & {
	parameter: {schedule: "0 10 * * 1-5", fault: pod: {}, paused: true}
	observed: outputs: schedule: (_live & {_paused: "true", _status: time: "2026-12-16T10:00:00Z"}).out
	expect: {
		healthy: true
		message: "Paused"
		details: paused: "true"
	}
}

"refuses a value with mode one": test.#TraitRender & _sched & {
	parameter: {schedule: "@daily", fault: pod: {}, value: 2}
	expect: error: =~"value is read only with mode fixed, fixed-percent or random-max-percent"
}

"refuses a percentage over 100": test.#TraitRender & _sched & {
	parameter: {schedule: "@daily", fault: pod: {}, mode: "fixed-percent", value: 101}
	expect: error: =~"value 101 is a percentage, at most 100"
}

"refuses container-kill without its containers": test.#TraitRender & _sched & {
	parameter: {schedule: "@daily", fault: pod: action: "container-kill"}
	expect: error: =~"pod action container-kill needs containerNames"
}

"refuses a grace period on any pod action but pod-kill": test.#TraitRender & _sched & {
	parameter: {schedule: "@daily", fault: pod: {action: "pod-failure", gracePeriod: 5}}
	expect: error: =~"gracePeriod is read only with pod action pod-kill"
}

"refuses a partition from nothing": test.#TraitRender & _sched & {
	parameter: {schedule: "@daily", fault: network: action: "partition"}
	expect: error: =~"network partition needs target or externalTargets"
}

"refuses stress with nothing to load": test.#TraitRender & _sched & {
	parameter: {schedule: "@daily", fault: stress: {}}
	expect: error: =~"stress needs cpu, memory or both"
}

"reads a Schedule that has never run, whose time Chaos Mesh writes as null": test.#TraitStatus & _sched & {
	parameter: {schedule: "0 10 * * 1-5", fault: pod: {}}
	observed: outputs: schedule: (_live & {_status: time: null}).out
	expect: {
		healthy: true
		message: "On 0 10 * * 1-5, not run yet"
		details: {lastRun: "", running: "0"}
	}
}
