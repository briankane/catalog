import (
	"crypto/sha256"
	"encoding/hex"
	"list"
	"strings"
	"vela/kube"
	"vela/test"
)

// The step chaos in Application shop, namespace shop.
_exp: {
	definition: "chaos-mesh/v1alpha1/experiment"
	crds: ["crds/chaos-mesh.yaml"]
	context: {appName: "shop", namespace: "shop", stepName: "chaos"}
}

// The fault's name: the Application and step, then a hash naming this run of the step.
_name: "shop-chaos-\(strings.SliceRunes(hex.Encode(sha256.Sum256("shop/shop/chaos/test-step-id")), 0, 10))"

// A pod of component c of shop, one of the step's targets.
_pod: {
	_n: string
	_c: *"web" | string
	_l: {...}
	out: {
		apiVersion: "v1"
		kind:       "Pod"
		metadata: {
			name:      _n
			namespace: "shop"
			labels: {"app.oam.dev/name": "shop", "app.oam.dev/component": _c} & _l
		}
		spec: containers: [{name: "web", image: "nginx"}]
		status: {phase: "Running", conditions: [{type: "Ready", status: [if _ready {"True"}, "False"][0]}]}
	}
	_ready: *true | bool
}
_web: [for i in ["a", "b", "c", "d"] {(_pod & {_n: "web-\(i)"}).out}]
_annotated: {apiVersion: "v1", kind: "Namespace", metadata: {name: "shop", annotations: "chaos-mesh.org/inject": "enabled"}}

// A fault the step made earlier, with the status Chaos Mesh gave it.
_fault: {
	_kind: *"PodChaos" | string
	_spec: *{action: "pod-kill", mode: "one", selector: namespaces: ["shop"], duration: "1m"} | {...}
	_phase: *"Run" | "Stop"
	_conditions: *[] | [...]
	_records: *[] | [...]
	_annotations: *{} | {...}
	out: {
		apiVersion: "chaos-mesh.org/v1alpha1"
		kind:       _kind
		metadata: {name: _name, namespace: "shop", annotations: _annotations}
		spec: _spec
		status: {
			conditions: _conditions
			experiment: {desiredPhase: _phase, containerRecords: _records}
		}
	}
}
_c: {
	_t: string
	_s: *"True" | "False"
	out: {type: _t, status: _s}
}
_injectedRecord: {
	_n: string
	out: {id: "shop/\(_n)", selectorKey: ".", phase: "Injected", injectedCount: 1, recoveredCount: 0}
}
_recoveredRecord: {
	_n: string
	out: {id: "shop/\(_n)", selectorKey: ".", phase: "Not Injected", injectedCount: 1, recoveredCount: 1}
}
_running: [(_c & {_t: "Selected"}).out, (_c & {_t: "AllInjected"}).out, (_c & {_t: "AllRecovered", _s: "False"}).out]
_over: [(_c & {_t: "Selected"}).out, (_c & {_t: "AllInjected", _s: "False"}).out, (_c & {_t: "AllRecovered"}).out]

// A StatusCheck the step made earlier: passed and failed probes, and whether it tripped.
_check: {
	_ok:       *8 | int
	_bad:      *0 | int
	_tripped:  *false | bool
	_complete: *false | bool
	out: {
		apiVersion: "chaos-mesh.org/v1alpha1"
		kind:       "StatusCheck"
		metadata: {name: _name, namespace: "shop"}
		spec: {type: "HTTP", http: {url: "http://web.shop.svc:8000/healthz", criteria: statusCode: "200"}}
		status: {
			count: _ok + _bad
			records: [for _ in list.Repeat([0], _ok) {outcome: "Success", startTime: "2026-12-16T10:00:00Z"}, for _ in list.Repeat([0], _bad) {outcome: "Failure", startTime: "2026-12-16T10:01:00Z"}]
			conditions: [
				{type: "FailureThresholdExceed", status: [if _tripped {"True"}, "False"][0], reason: "StatusCheckFailureThresholdExceed", lastProbeTime: "2026-12-16T10:01:00Z", lastTransitionTime: "2026-12-16T10:01:00Z"},
				{type: "Completed", status: [if _complete || _tripped {"True"}, "False"][0], reason: "StatusCheckDurationExceed", lastProbeTime: "2026-12-16T10:01:00Z", lastTransitionTime: "2026-12-16T10:01:00Z"},
			]
		}
	}
}

// A check that the step's object of kind _kind is gone, or was never made.
_gone: {
	_kind: *"PodChaos" | string
	out: {
		call: kube.#Read & {$params: value: {apiVersion: "chaos-mesh.org/v1alpha1", kind: _kind, metadata: {name: _name, namespace: "shop"}}}
		returns: err: =~"not found"
	}
}

"pod-kill on one of the Application's pods by default, in its own namespace, noting how many there were": test.#WorkflowStepExec & _exp & {
	parameter: fault: pod: {}
	resources: _web
	expect: {
		phase:   "running"
		message: "Starting pod kill on one pod of shop"
		resources: [{
			apiVersion: "chaos-mesh.org/v1alpha1"
			kind:       "PodChaos"
			metadata: {
				name: _name
				labels: {"app.oam.dev/name": "shop", "chaos-mesh.oam.dev/step": "chaos"}
				annotations: "chaos-mesh.oam.dev/pods": "4"
			}
			spec: {
				action: "pod-kill"
				mode:   "one"
				selector: {namespaces: ["shop"], labelSelectors: {"app.oam.dev/name": "shop"} @exact()}
			} @exact()
		}]
	}
}

"component and labels narrow the Application's pods, and never reach past them": test.#WorkflowStepExec & _exp & {
	parameter: {
		fault: pod: action: "pod-failure"
		component: "web"
		labels: tier: "edge"
		mode:     "fixed-percent"
		value:    50
		duration: "2m"
	}
	resources: [for p in _web {p & {metadata: labels: tier: "edge"}}]
	expect: {
		message: "Starting pod failure on 50% of pods of shop/web for 2m"
		resources: [{
			apiVersion: "chaos-mesh.org/v1alpha1"
			kind:       "PodChaos"
			metadata: name: _name
			spec: {
				action: "pod-failure"
				mode:   "fixed-percent"
				value:  "50"
				selector: {namespaces: ["shop"], labelSelectors: {"app.oam.dev/name": "shop", "app.oam.dev/component": "web", tier: "edge"} @exact()}
			}
		}]
	}
}

"refuses labels naming another Application": test.#WorkflowStepExec & _exp & {
	parameter: {fault: pod: {}, labels: "app.oam.dev/name": "payments"}
	resources: _web
	expect: {
		phase:   "failed"
		message: "labels can't set app.oam.dev/name: the step always targets this Application's pods; name the component with component"
		checks: fault: _gone.out
	}
}

"refuses a mode that needs a value without one": test.#WorkflowStepExec & _exp & {
	parameter: {fault: pod: {}, mode: "fixed"}
	resources: _web
	expect: {phase: "failed", message: "mode fixed needs value: how many pods, or what percentage of them"}
}

"refuses a value with mode one": test.#WorkflowStepExec & _exp & {
	parameter: {fault: pod: {}, value: 2}
	resources: _web
	expect: {phase: "failed", message: "value is read only with mode fixed, fixed-percent or random-max-percent"}
}

"refuses a percentage over 100": test.#WorkflowStepExec & _exp & {
	parameter: {fault: pod: {}, mode: "random-max-percent", value: "150"}
	resources: _web
	expect: {phase: "failed", message: "value 150 is a percentage, at most 100"}
}

"container-kill needs the containers to kill": test.#WorkflowStepExec & _exp & {
	parameter: fault: pod: action: "container-kill"
	resources: _web
	expect: {phase: "failed", message: "pod action container-kill needs containerNames: the containers to kill"}
}

"container-kill names its containers": test.#WorkflowStepExec & _exp & {
	parameter: fault: pod: {action: "container-kill", containerNames: ["web"]}
	resources: _web
	expect: resources: [{apiVersion: "chaos-mesh.org/v1alpha1", kind: "PodChaos", metadata: name: _name, spec: {action: "container-kill", containerNames: ["web"]}}]
}

"fails at once when no pod of the Application matches": test.#WorkflowStepExec & _exp & {
	parameter: {fault: pod: {}, component: "api"}
	resources: _web
	expect: {
		phase:   "failed"
		message: "shop/api: no pods in shop match app.oam.dev/name=shop, app.oam.dev/component=api"
		checks: fault: _gone.out
	}
}

"network delay to all of the pods": test.#WorkflowStepExec & _exp & {
	parameter: {
		fault: network: {action: "delay", delay: {latency: "200ms", jitter: "50ms"}}
		component: "web"
		mode:      "all"
		duration:  "3m"
	}
	resources: _web
	expect: {
		message: "Starting network delay 200ms on all pods of shop/web for 3m"
		resources: [{
			apiVersion: "chaos-mesh.org/v1alpha1"
			kind:       "NetworkChaos"
			metadata: name: _name
			spec: {
				action:    "delay"
				direction: "to"
				delay: {latency: "200ms", jitter: "50ms"}
				mode:     "all"
				duration: "3m"
				target?:  _|_
			}
		}]
	}
}

"network loss, duplicate and corrupt percentages reach Chaos Mesh as text": test.#WorkflowStepExec & _exp & {
	parameter: fault: network: {action: "loss", loss: {loss: 25, correlation: 50}}
	resources: _web
	expect: {
		message: "Starting network loss 25% on one pod of shop for 1m"
		resources: [{apiVersion: "chaos-mesh.org/v1alpha1", kind: "NetworkChaos", metadata: name: _name, spec: {
			loss: {loss: "25", correlation: "50"} @exact()
		}}]
	}
}

"a network target stays within the Application": test.#WorkflowStepExec & _exp & {
	parameter: fault: network: {
		action:    "partition"
		direction: "both"
		target: {component: "db", labels: {"app.oam.dev/name": "payments", role: "primary"}}
	}
	resources: _web
	expect: resources: [{
		apiVersion: "chaos-mesh.org/v1alpha1"
		kind:       "NetworkChaos"
		metadata: name: _name
		spec: {
			action:    "partition"
			direction: "both"
			target: {
				mode: "all"
				selector: {namespaces: ["shop"], labelSelectors: {"app.oam.dev/name": "shop", "app.oam.dev/component": "db", role: "primary"} @exact()} @exact()
			} @exact()
		}
	}]
}

"refuses a partition from nothing": test.#WorkflowStepExec & _exp & {
	parameter: fault: network: action: "partition"
	resources: _web
	expect: {phase: "failed", message: "network partition needs target or externalTargets: what to cut the pods off from"}
}

"network bandwidth with external targets": test.#WorkflowStepExec & _exp & {
	parameter: fault: network: {action: "bandwidth", bandwidth: rate: "1mbps", externalTargets: ["api.example.com"]}
	resources: _web
	expect: {
		message: "Starting network bandwidth 1mbps on one pod of shop for 1m"
		resources: [{apiVersion: "chaos-mesh.org/v1alpha1", kind: "NetworkChaos", metadata: name: _name, spec: {
			bandwidth: {rate: "1mbps", limit: 20971520, buffer: 10000}
			externalTargets: ["api.example.com"]
		}}]
	}
}

"stress loads CPU and memory": test.#WorkflowStepExec & _exp & {
	parameter: fault: stress: {cpu: load: 80, memory: size: "256MB"}
	resources: _web
	expect: {
		message: "Starting CPU stress 80% and memory stress 256MB on one pod of shop for 1m"
		resources: [{apiVersion: "chaos-mesh.org/v1alpha1", kind: "StressChaos", metadata: name: _name, spec: {
			stressors: {cpu: {workers: 1, load: 80}, memory: {workers: 1, size: "256MB"}} @exact()
		}}]
	}
}

"refuses stress with nothing to load": test.#WorkflowStepExec & _exp & {
	parameter: fault: stress: {}
	resources: _web
	expect: {phase: "failed", message: "stress needs cpu, memory or both"}
}

"http aborts requests on a port": test.#WorkflowStepExec & _exp & {
	parameter: fault: http: {port: 8000, path: "/api/*"}
	resources: _web
	expect: {
		message: "Starting HTTP abort on one pod of shop for 1m"
		resources: [{apiVersion: "chaos-mesh.org/v1alpha1", kind: "HTTPChaos", metadata: name: _name, spec: {target: "Request", port: 8000, path: "/api/*", abort: true, delay?: _|_, replace?: _|_}}]
	}
}

"http replaces responses with an error": test.#WorkflowStepExec & _exp & {
	parameter: fault: http: {target: "Response", port: 8000, action: "replace", replace: code: 503}
	resources: _web
	expect: {
		message: "Starting HTTP replace with 503 on one pod of shop for 1m"
		resources: [{apiVersion: "chaos-mesh.org/v1alpha1", kind: "HTTPChaos", metadata: name: _name, spec: {target: "Response", path: "*", replace: {code: 503} @exact(), abort?: _|_}}]
	}
}

"custom runs another kind with the step's selector": test.#WorkflowStepExec & _exp & {
	parameter: fault: custom: {kind: "IOChaos", spec: {action: "latency", volumePath: "/data", path: "/data/**/*", delay: "100ms", percent: 50}}
	resources: _web
	expect: {
		message: "Starting IOChaos on one pod of shop for 1m"
		resources: [{
			apiVersion: "chaos-mesh.org/v1alpha1"
			kind:       "IOChaos"
			metadata: name: _name
			spec: {
				action:     "latency"
				volumePath: "/data"
				delay:      "100ms"
				percent:    50
				selector: {namespaces: ["shop"], labelSelectors: {"app.oam.dev/name": "shop"} @exact()}
				mode:     "one"
				duration: "1m"
			}
		}]
	}
}

"refuses a custom spec with its own selector": test.#WorkflowStepExec & _exp & {
	parameter: fault: custom: {kind: "TimeChaos", spec: {timeOffset: "-1h", selector: namespaces: ["payments"]}}
	resources: _web
	expect: {
		phase:   "failed"
		message: "custom.spec can't set selector: the step always targets this Application's pods in its own namespace"
		checks: fault: (_gone & {_kind: "TimeChaos"}).out
	}
}

"refuses a custom spec reaching another Chaos Mesh cluster": test.#WorkflowStepExec & _exp & {
	parameter: fault: custom: {kind: "TimeChaos", spec: {timeOffset: "-1h", remoteCluster: "prod"}}
	resources: _web
	expect: {phase: "failed", message: "custom.spec can't set remoteCluster: the step always targets this Application's pods in its own namespace"}
}

"refuses a custom spec setting the step's own fields": test.#WorkflowStepExec & _exp & {
	parameter: fault: custom: {kind: "TimeChaos", spec: {timeOffset: "-1h", duration: "1h"}}
	resources: _web
	expect: {phase: "failed", message: "custom.spec can't set duration: set it on the step"}
}

"statusCheck runs an HTTP check beside the fault for as long as it lasts": test.#WorkflowStepExec & _exp & {
	parameter: {
		fault: pod: {}
		duration: "2m"
		statusCheck: {url: "http://web.shop.svc:8000/healthz", statusCode: "200-299", failureThreshold: 5}
	}
	resources: _web
	expect: resources: [{
		apiVersion: "chaos-mesh.org/v1alpha1"
		kind:       "StatusCheck"
		metadata: name: _name
		spec: {
			mode:                "Continuous"
			type:                "HTTP"
			duration:            "2m"
			intervalSeconds:     5
			timeoutSeconds:      2
			failureThreshold:    5
			recordsHistoryLimit: 1000
			http: {url: "http://web.shop.svc:8000/healthz", method: "GET", criteria: statusCode: "200-299"}
		}
	}, {apiVersion: "chaos-mesh.org/v1alpha1", kind: "PodChaos", metadata: name: _name}]
}

"cluster runs everything on that cluster": test.#WorkflowStepExec & _exp & {
	parameter: {fault: pod: {}, cluster: "staging"}
	mocks: "vela/kube": {
		"#List": [{$params: resource: kind: "Pod", $returns: values: items: [_web[0]]}, {$params: resource: kind: "Event", $returns: values: items: []}]
		"#Read": {$returns: err: "not found"}
		"#Apply": {$returns: {}}
	}
	expect: {
		phase: "running"
		calls: "vela/kube": {
			"#List": [{$params: cluster: "staging"}, {$params: cluster: "staging"}]
			"#Read": [{$params: cluster: "staging"}, {$params: cluster: "staging"}, {$params: cluster: "staging"}]
			"#Apply": [{$params: {cluster: "staging", value: kind: "PodChaos"}}]
		}
	}
}

// Chaos Mesh writes every condition False as it starts, so Selected False means no pods only once the fault is over.
"waits while Chaos Mesh has yet to select pods, saying what an unannotated namespace needs": test.#WorkflowStepExec & _exp & {
	parameter: fault: pod: {}
	resources: [for p in _web {p}, (_fault & {_conditions: [{type: "Selected", status: "False"}]}).out]
	expect: {
		phase:   "running"
		message: "Waiting for Chaos Mesh to select shop's pods for pod kill. Chaos Mesh injects only into namespaces annotated chaos-mesh.org/inject=enabled while the addon's filterNamespaces is on: kubectl annotate namespace shop chaos-mesh.org/inject=enabled"
	}
}

"fails when Chaos Mesh selects no pods, naming the namespace filter's annotation": test.#WorkflowStepExec & _exp & {
	parameter: fault: pod: {}
	resources: [for p in _web {p}, (_fault & {_conditions: [{type: "Selected", status: "False"}]}).out, {
		apiVersion: "v1"
		kind:       "Event"
		metadata: {name: "\(_name).18a2b", namespace: "shop"}
		involvedObject: {apiVersion: "chaos-mesh.org/v1alpha1", kind: "PodChaos", name: _name, namespace: "shop"}
		reason:  "Failed"
		message: "Failed to select targets: no pod is selected"
		type:    "Warning"
	}]
	expect: {
		phase:   "failed"
		message: "shop: Chaos Mesh selected no pods for pod kill: Failed to select targets: no pod is selected. Chaos Mesh injects only into namespaces annotated chaos-mesh.org/inject=enabled while the addon's filterNamespaces is on: kubectl annotate namespace shop chaos-mesh.org/inject=enabled"
		checks: fault: _gone.out
	}
}

"fails when Chaos Mesh selects no pods in an annotated namespace, with its reason": test.#WorkflowStepExec & _exp & {
	parameter: fault: pod: {}
	resources: [for p in _web {p}, (_fault & {_phase: "Stop", _conditions: [{type: "Selected", status: "False", reason: "no pod is selected"}]}).out]
	mocks: "vela/kube": "#Read": [{$params: value: kind: "Namespace", $returns: value: _annotated}]
	expect: {
		phase:   "failed"
		message: "shop: Chaos Mesh selected no pods for pod kill: no pod is selected"
	}
}

"waits while Chaos Mesh injects, passing on what it reports": test.#WorkflowStepExec & _exp & {
	parameter: fault: pod: {}
	resources: [for p in _web {p}, (_fault & {
		_conditions: [(_c & {_t: "Selected"}).out, (_c & {_t: "AllInjected", _s: "False"}).out]
		_records: [{id: "shop/web-a", selectorKey: ".", phase: "Not Injected", injectedCount: 0, recoveredCount: 0, events: [{type: "Failed", operation: "Apply", message: "rpc error: dial unix /run/containerd/containerd.sock: connect: no such file or directory", timestamp: "2026-12-16T10:00:00Z"}]}]
	}).out]
	expect: {
		phase:   "running"
		message: "Injecting pod kill into shop: 0 of 4 pods so far; Chaos Mesh reports: rpc error: dial unix /run/containerd/containerd.sock: connect: no such file or directory"
	}
}

"waits while the fault runs, counting its pods": test.#WorkflowStepExec & _exp & {
	parameter: {fault: network: {action: "delay", delay: latency: "200ms"}, mode: "fixed", value: 2, duration: "2m"}
	resources: [for p in _web {p}, (_fault & {
		_kind: "NetworkChaos"
		_spec: {action: "delay", mode: "fixed", value: "2", selector: namespaces: ["shop"], delay: latency: "200ms"}
		_conditions: _running
		_records: [(_injectedRecord & {_n: "web-a"}).out, (_injectedRecord & {_n: "web-b"}).out]
	}).out]
	expect: {
		phase:   "running"
		message: "shop: network delay 200ms on 2 of 4 pods for 2m"
	}
}

"passes once the fault is over, and removes it": test.#WorkflowStepExec & _exp & {
	parameter: {fault: pod: action: "pod-failure", mode: "fixed-percent", value: 50}
	resources: [for p in _web {p}, (_fault & {
		_phase:      "Stop"
		_conditions: _over
		_records: [(_recoveredRecord & {_n: "web-a"}).out, (_recoveredRecord & {_n: "web-b"}).out]
	}).out]
	expect: {
		phase:   "succeeded"
		message: "shop: pod failure on 2 of 4 pods for 1m"
		checks: fault: _gone.out
	}
}

// A pod or container kill is over at once: Chaos Mesh never stops or recovers it, so the step waits for the pods.
_killed: (_fault & {
	_annotations: "chaos-mesh.oam.dev/pods": "4"
	_conditions: _running
	_records: [(_injectedRecord & {_n: "web-a"}).out, (_injectedRecord & {_n: "web-b"}).out]
}).out
_replaced: [for i in ["c", "d", "e", "f"] {(_pod & {_n: "web-\(i)"}).out}]

"passes a pod kill once the pods it killed are replaced and every pod is ready": test.#WorkflowStepExec & _exp & {
	parameter: {fault: pod: {}, mode: "fixed-percent", value: 50}
	resources: [for p in _replaced {p}, _killed]
	expect: {
		phase:   "succeeded"
		message: "shop: pod kill on 2 of 4 pods, all 4 ready again"
		checks: fault: _gone.out
	}
}

"waits for a killed pod's replacement to be ready": test.#WorkflowStepExec & _exp & {
	parameter: {fault: pod: {}, mode: "fixed-percent", value: 50}
	resources: [_replaced[0], _replaced[1], _replaced[2], (_pod & {_n: "web-f", _ready: false}).out, _killed]
	expect: {
		phase:   "running"
		message: "shop: pod kill on 2 of 4 pods, 3 of 4 ready again"
	}
}

"waits while a pod it killed is still there": test.#WorkflowStepExec & _exp & {
	parameter: {fault: pod: {}, mode: "fixed-percent", value: 50}
	resources: [for p in _web {p}, _killed]
	expect: {
		phase:   "running"
		message: "shop: pod kill on 2 of 4 pods, 2 of 4 ready again"
	}
}

"a container kill keeps its pods, so it passes once they are all ready": test.#WorkflowStepExec & _exp & {
	parameter: {fault: pod: {action: "container-kill", containerNames: ["web"]}, mode: "fixed-percent", value: 50}
	resources: [for p in _web {p}, _killed]
	expect: {
		phase:   "succeeded"
		message: "shop: container kill on 2 of 4 pods, all 4 ready again"
	}
}

"a pod kill with a health check passes only once the check has run its duration": test.#WorkflowStepExec & _exp & {
	parameter: {fault: pod: {}, mode: "fixed-percent", value: 50, statusCheck: url: "http://web.shop.svc:8000/healthz"}
	resources: [for p in _replaced {p}, (_check & {_ok: 6}).out, _killed]
	expect: {
		phase:   "running"
		message: "shop: pod kill on 2 of 4 pods, all 4 ready again, health check held (6/6)"
	}
}

"a pod kill with a health check passes once the check is complete": test.#WorkflowStepExec & _exp & {
	parameter: {fault: pod: {}, mode: "fixed-percent", value: 50, statusCheck: url: "http://web.shop.svc:8000/healthz"}
	resources: [for p in _replaced {p}, (_check & {_ok: 24, _complete: true}).out, _killed]
	expect: {
		phase:   "succeeded"
		message: "shop: pod kill on 2 of 4 pods, all 4 ready again, health check held (24/24)"
		checks: {fault: _gone.out, check: (_gone & {_kind: "StatusCheck"}).out}
	}
}

"fails a fault that reached no pod by its end, with Chaos Mesh's reason": test.#WorkflowStepExec & _exp & {
	parameter: fault: pod: action: "pod-failure"
	resources: [for p in _web {p}, (_fault & {
		_phase:      "Stop"
		_conditions: _over
		_records: [{id: "shop/web-a", selectorKey: ".", phase: "Not Injected", injectedCount: 0, recoveredCount: 0, events: [{type: "Failed", operation: "Apply", message: "container runtime unreachable", timestamp: "2026-12-16T10:00:00Z"}]}]
	}).out]
	expect: {
		phase:   "failed"
		message: "shop: pod failure reached no pods: container runtime unreachable"
		checks: fault: _gone.out
	}
}

"fails a fault Chaos Mesh couldn't inject by its end, though it never recovered either": test.#WorkflowStepExec & _exp & {
	parameter: fault: network: {action: "delay", delay: latency: "300ms"}
	resources: [for p in _web {p}, (_fault & {
		_kind: "NetworkChaos"
		_spec: {action: "delay", mode: "one", selector: namespaces: ["shop"], delay: latency: "300ms"}
		_phase: "Stop"
		_conditions: [(_c & {_t: "Selected"}).out, (_c & {_t: "AllInjected", _s: "False"}).out, (_c & {_t: "AllRecovered", _s: "False"}).out]
		_records: [{id: "shop/web-a", selectorKey: ".", phase: "Not Injected/Wait", injectedCount: 0, recoveredCount: 0, events: [{type: "Failed", operation: "Apply", message: "failed to apply for pod shop/web-a: unable to flush ip sets for pod web-a", timestamp: "2026-12-16T10:00:00Z"}]}]
	}).out]
	expect: {
		phase:   "failed"
		message: "shop: network delay 300ms reached no pods: failed to apply for pod shop/web-a: unable to flush ip sets for pod web-a"
		checks: fault: (_gone & {_kind: "NetworkChaos"}).out
	}
}

_withCheck: {
	fault: pod: action: "pod-failure"
	mode:  "fixed-percent"
	value: 50
	statusCheck: url: "http://web.shop.svc:8000/healthz"
}

"passes with the health check's count when it held": test.#WorkflowStepExec & _exp & {
	parameter: _withCheck
	resources: [for p in _web {p}, (_check & {_ok: 24}).out, (_fault & {
		_phase:      "Stop"
		_conditions: _over
		_records: [(_recoveredRecord & {_n: "web-a"}).out, (_recoveredRecord & {_n: "web-b"}).out]
	}).out]
	expect: {
		phase:   "succeeded"
		message: "shop: pod failure on 2 of 4 pods for 1m, health check held (24/24)"
		checks: {fault: _gone.out, check: (_gone & {_kind: "StatusCheck"}).out}
	}
}

"stops the fault and fails the moment the health check trips": test.#WorkflowStepExec & _exp & {
	parameter: _withCheck
	resources: [for p in _web {p}, (_check & {_ok: 6, _bad: 3, _tripped: true}).out, (_fault & {
		_conditions: _running
		_records: [(_injectedRecord & {_n: "web-a"}).out, (_injectedRecord & {_n: "web-b"}).out]
	}).out]
	expect: {
		phase:   "failed"
		message: "shop: health check failed during pod failure (6/9 passed), so the fault was stopped"
		checks: {fault: _gone.out, check: (_gone & {_kind: "StatusCheck"}).out}
	}
}

"warn lets the fault run on after the health check trips": test.#WorkflowStepExec & _exp & {
	parameter: _withCheck & {onFailure: "warn"}
	resources: [for p in _web {p}, (_check & {_ok: 6, _bad: 3, _tripped: true}).out, (_fault & {
		_conditions: _running
		_records: [(_injectedRecord & {_n: "web-a"}).out, (_injectedRecord & {_n: "web-b"}).out]
	}).out]
	expect: {
		phase:   "running"
		message: "shop: pod failure on 2 of 4 pods for 1m, health check failed (6/9 passed)"
	}
}

"warn passes at the end, saying the health check failed": test.#WorkflowStepExec & _exp & {
	parameter: _withCheck & {onFailure: "warn"}
	resources: [for p in _web {p}, (_check & {_ok: 6, _bad: 3, _tripped: true}).out, (_fault & {
		_phase:      "Stop"
		_conditions: _over
		_records: [(_recoveredRecord & {_n: "web-a"}).out, (_recoveredRecord & {_n: "web-b"}).out]
	}).out]
	expect: {
		phase:   "succeeded"
		message: "shop: pod failure on 2 of 4 pods for 1m, health check failed (6/9 passed)"
	}
}

"refuses a duration Chaos Mesh can't read": test.#WorkflowStepExec & _exp & {
	parameter: {fault: pod: {}, duration: "two minutes"}
	resources: _web
	expect: {phase: "failed", message: "duration is not a duration Chaos Mesh reads, such as 30s, 2m or 1h"}
}

"refuses a grace period on any pod action but pod-kill": test.#WorkflowStepExec & _exp & {
	parameter: fault: pod: {action: "pod-failure", gracePeriod: 5}
	resources: _web
	expect: {phase: "failed", message: "gracePeriod is read only with pod action pod-kill"}
}

"refuses two faults at once": test.#WorkflowStepExec & _exp & {
	parameter: fault: {pod: {}, stress: cpu: load: 50}
	resources: _web
	expect: {phase: "failed", message: =~"fault is not one Chaos Mesh fault: give exactly one of pod, network, stress, http or custom"}
}

"fails rather than passes when what it reads makes no sense": test.#WorkflowStepExec & _exp & {
	parameter: fault: pod: {}
	mocks: "vela/kube": {
		"#List": {$returns: values: items: [_web[0]]}
		"#Read": {$returns: err: "not found"}
		"#Apply": {$returns: {}}
	}
	expect: {phase: "failed", message: =~"^shop: the step couldn't read the fault's state"}
}

"waits for a fault from an earlier run that is still going away": test.#WorkflowStepExec & _exp & {
	parameter: fault: pod: {}
	resources: _web
	mocks: "vela/kube": "#Read": [{
		$params: value: kind: "PodChaos"
		$returns: value: (_fault & {_phase: "Stop", _conditions: _over}).out & {metadata: {deletionTimestamp: "2026-12-16T10:00:00Z", finalizers: ["chaos-mesh/records"]}}
	}]
	expect: {
		phase:   "running"
		message: "Waiting for \(_name), from an earlier run of this step, to be removed: Chaos Mesh is recovering it"
	}
}
