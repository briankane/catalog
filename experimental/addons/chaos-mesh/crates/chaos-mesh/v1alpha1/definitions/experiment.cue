import (
	"crypto/sha256"
	"encoding/hex"
	"list"
	"strconv"
	"strings"
	"vela/builtin"
	"vela/kube"
)

experiment: {
	type:        "workflow-step"
	alias:       "Chaos experiment"
	description: "Runs one Chaos Mesh fault against this Application's own pods for a set time, such as killing half of them or adding 200ms of latency, optionally with an HTTP health check beside it, and passes the step once the fault is over and the check held. The fault is removed when the step ends, pass or fail."
}

template: {
	_ns:  context.namespace
	_app: context.name
	_on: {cluster: parameter.cluster}

	// The pods a fault may touch: this Application's own, in its own namespace, narrowed by component and labels.
	_appLabels: {
		"app.oam.dev/name": _app
		if parameter.component != _|_ {"app.oam.dev/component": parameter.component}
	}
	_labels: {
		_appLabels
		if parameter.labels != _|_ for k, v in parameter.labels if _appLabels[k] == _|_ {(k): v}
	}
	_selector: {namespaces: [_ns], labelSelectors: _labels}
	_who: [if parameter.component != _|_ {"\(_app)/\(parameter.component)"}, _app][0]
	_matching: strings.Join([for k, v in _labels {"\(k)=\(v)"}], ", ")

	_value: [if parameter.value != _|_ {"\(parameter.value)"}, ""][0]
	_scope: {
		one:                  "one pod"
		all:                  "all pods"
		fixed:                "\(_value) pods"
		"fixed-percent":      "\(_value)% of pods"
		"random-max-percent": "up to \(_value)% of pods"
	}[parameter.mode]

	_f: parameter.fault
	_fault: {
		if _f.pod != _|_ {
			kind: "PodChaos"
			desc: strings.Replace(_f.pod.action, "-", " ", -1)
			spec: {
				action: _f.pod.action
				if _f.pod.containerNames != _|_ {containerNames: _f.pod.containerNames}
				if _f.pod.gracePeriod != _|_ {gracePeriod: _f.pod.gracePeriod}
			}
		}
		if _f.network != _|_ {
			let N = _f.network
			kind: "NetworkChaos"
			desc: "network \(N.action)" + {
				delay:     " \(N.delay.latency)"
				loss:      " \(N.loss.loss)%"
				duplicate: " \(N.duplicate.duplicate)%"
				corrupt:   " \(N.corrupt.corrupt)%"
				partition: ""
				bandwidth: " \(N.bandwidth.rate)"
			}[N.action]
			spec: {
				action:    N.action
				direction: N.direction
				if N.action == "delay" {delay: N.delay}
				if N.action == "loss" {loss: {loss: "\(N.loss.loss)", if N.loss.correlation != _|_ {correlation: "\(N.loss.correlation)"}}}
				if N.action == "duplicate" {duplicate: {duplicate: "\(N.duplicate.duplicate)", if N.duplicate.correlation != _|_ {correlation: "\(N.duplicate.correlation)"}}}
				if N.action == "corrupt" {corrupt: {corrupt: "\(N.corrupt.corrupt)", if N.corrupt.correlation != _|_ {correlation: "\(N.corrupt.correlation)"}}}
				if N.action == "bandwidth" {bandwidth: N.bandwidth}
				if N.target != _|_ {
					target: {
						mode: N.target.mode
						if N.target.value != _|_ {value: "\(N.target.value)"}
						selector: {
							namespaces: [_ns]
							labelSelectors: {
								"app.oam.dev/name": _app
								if N.target.component != _|_ {"app.oam.dev/component": N.target.component}
								if N.target.labels != _|_ for k, v in N.target.labels if k != "app.oam.dev/name" && k != "app.oam.dev/component" {(k): v}
							}
						}
					}
				}
				if N.externalTargets != _|_ {externalTargets: N.externalTargets}
			}
		}
		if _f.stress != _|_ {
			let S = _f.stress
			kind: "StressChaos"
			desc: strings.Join([
				if S.cpu != _|_ {"CPU stress \(S.cpu.load)%"},
				if S.memory != _|_ {"memory stress \(S.memory.size)"},
			], " and ")
			spec: {
				stressors: {
					if S.cpu != _|_ {cpu: S.cpu}
					if S.memory != _|_ {memory: S.memory}
				}
				if S.containerNames != _|_ {containerNames: S.containerNames}
			}
		}
		if _f.http != _|_ {
			let H = _f.http
			kind: "HTTPChaos"
			desc: "HTTP \(H.action)" + {
				abort: ""
				delay: " \(H.delay)"
				replace: [if H.replace.code != _|_ {" with \(H.replace.code)"}, ""][0]
			}[H.action]
			spec: {
				target: H.target
				port:   H.port
				path:   H.path
				if H.method != _|_ {method: H.method}
				if H.action == "abort" {abort: true}
				if H.action == "delay" {delay: H.delay}
				if H.action == "replace" {replace: H.replace}
			}
		}
		if _f.custom != _|_ {
			kind: _f.custom.kind
			desc: _f.custom.kind
			spec: _f.custom.spec
		}
	}

	// A pod or container kill is over at once, and Chaos Mesh never stops or recovers it: the step watches the pods
	// come back instead. Every other fault runs for duration, and Chaos Mesh recovers it then.
	_kill: [if _f.pod != _|_ if _f.pod.action != "pod-failure" {true}, false][0]
	_spec: {
		for k, v in _fault.spec {(k): v}
		selector: _selector
		mode:     parameter.mode
		if _value != "" {value: _value}
		if !_kill {duration: parameter.duration}
	}

	// One fault per step: its name carries the step's session. The step removes it as it ends, so the next run of the
	// step starts afresh.
	_prefix: strings.SliceRunes("\(_app)-\(context.stepName)", 0, list.Min([len("\(_app)-\(context.stepName)"), 52]))
	_name: strings.TrimSuffix(_prefix, "-") + "-" + strings.SliceRunes(hex.Encode(sha256.Sum256("\(_ns)/\(_app)/\(context.stepName)/\(context.stepSessionID)")), 0, 10)
	_api:  "chaos-mesh.org/v1alpha1"
	_meta: {
		name:      _name
		namespace: _ns
		labels: {"app.oam.dev/name": _app, "chaos-mesh.oam.dev/step": context.stepName}
	}

	_refusals: [
		if parameter.fault == _|_ {"fault is not one Chaos Mesh fault: give exactly one of pod, network, stress, http or custom, with the fields it takes"},
		if parameter.duration == _|_ {"duration is not a duration Chaos Mesh reads, such as 30s, 2m or 1h"},
		for k in ["app.oam.dev/name", "app.oam.dev/component"] if parameter.labels != _|_ if parameter.labels[k] != _|_ {
			"labels can't set \(k): the step always targets this Application's pods; name the component with component"
		},
		if parameter.mode =~ "^(fixed|fixed-percent|random-max-percent)$" && _value == "" {
			"mode \(parameter.mode) needs value: how many pods, or what percentage of them"
		},
		if parameter.mode =~ "^(one|all)$" && _value != "" {
			"value is read only with mode fixed, fixed-percent or random-max-percent"
		},
		if parameter.mode =~ "percent" && _value != "" if len(_value) > 3 || (len(_value) == 3 && _value != "100") {
			"value \(_value) is a percentage, at most 100"
		},
		if _f.pod != _|_ if _f.pod.action == "container-kill" && _f.pod.containerNames == _|_ {
			"pod action container-kill needs containerNames: the containers to kill"
		},
		if _f.pod != _|_ if _f.pod.action != "pod-kill" && _f.pod.gracePeriod != _|_ {
			"gracePeriod is read only with pod action pod-kill"
		},
		if _f.network != _|_ if _f.network.action == "partition" && _f.network.target == _|_ && _f.network.externalTargets == _|_ {
			"network partition needs target or externalTargets: what to cut the pods off from"
		},
		if _f.stress != _|_ if _f.stress.cpu == _|_ && _f.stress.memory == _|_ {
			"stress needs cpu, memory or both"
		},
		for k in ["selector", "remoteCluster", "mode", "value", "duration"] if _f.custom != _|_ if _f.custom.spec[k] != _|_ {
			[
				if k == "selector" || k == "remoteCluster" {"custom.spec can't set \(k): the step always targets this Application's pods in its own namespace"},
				"custom.spec can't set \(k): set it on the step",
			][0]
		},
	]

	pods: kube.#List & {
		$params: _on & {
			resource: {apiVersion: "v1", kind: "Pod"}
			filter: {namespace: _ns, matchingLabels: _labels}
		}
	}
	_items: *pods.$returns.values.items | []
	_total: len(_items)

	namespace: kube.#Read & {
		$params: _on & {value: {apiVersion: "v1", kind: "Namespace", metadata: {name: _ns, namespace: ""}}}
	}
	_annotated: *(namespace.$returns.value.metadata.annotations["chaos-mesh.org/inject"] == "enabled") | false

	fault: kube.#Read & {
		$params: _on & {value: {apiVersion: _api, kind: _fault.kind, metadata: _meta}}
	}
	_found: fault.$returns.err == _|_
	_st: *fault.$returns.value.status | {}
	_cond: {for c in *_st.conditions | [] {(c.type): c}}
	_records: *_st.experiment.containerRecords | []
	_injected: len([for r in _records if (*r.injectedCount | 0) > 0 {r}])
	_failures: [for r in _records for e in *r.events | [] if e.type == "Failed" if e.message != _|_ {e.message}]
	_lastFailure: [if len(_failures) > 0 {_failures[len(_failures)-1]}, ""][0]
	_stopped: *(_st.experiment.desiredPhase == "Stop") | false

	// How many pods matched when the fault started, which the fault carries, and how many are ready now. A pod a kill
	// took counts once its replacement is ready.
	_base: [if _found if fault.$returns.value.metadata.annotations["chaos-mesh.oam.dev/pods"] != _|_ {strconv.Atoi(fault.$returns.value.metadata.annotations["chaos-mesh.oam.dev/pods"])}, _total][0]
	_killedIDs: [if _kill if _f.pod.action == "pod-kill" for r in _records {r.id}]
	_readyNow: len([
		for p in _items
		if p.metadata.deletionTimestamp == _|_
		if !list.Contains(_killedIDs, "\(_ns)/\(p.metadata.name)")
		for c in *p.status.conditions | []
		if c.type == "Ready" && c.status == "True" {p},
	])
	_allReady:  _readyNow >= _base
	_checkDone: parameter.statusCheck == _|_ || (*_ccond.Completed | "") == "True"
	_recovered: [
		if _kill {_found && (*_cond.AllInjected.status | "") == "True" && _injected > 0 && _allReady && _checkDone},
		_found && _stopped && (*_cond.AllRecovered.status | "") == "True",
	][0]

	// Chaos Mesh reports a selector that matched nothing only as an Event on the fault.
	events: kube.#List & {
		$params: _on & {
			resource: {apiVersion: "v1", kind: "Event"}
			filter: namespace: _ns
		}
	}
	_selectFailed: [
		for e in *events.$returns.values.items | []
		if e.involvedObject.kind == _fault.kind
		if e.involvedObject.name == _name
		if e.reason == "Failed"
		if strings.HasPrefix(e.message, "Failed to select") {e.message},
	]

	// Read whether or not the step has a check: a task inside a condition can run again after the clean-up.
	check: kube.#Read & {
		$params: _on & {value: {apiVersion: _api, kind: "StatusCheck", metadata: _meta}}
	}
	_cs: [if parameter.statusCheck != _|_ if check.$returns.value.status != _|_ {check.$returns.value.status}, {}][0]
	_ccond: {for c in *_cs.conditions | [] {(c.type): c.status}}
	_probes: *_cs.count | 0
	_passed: len([for r in *_cs.records | [] if r.outcome == "Success" {r}])
	_tripped: (*_ccond.FailureThresholdExceed | "") == "True"
	_held:    "health check held (\(_passed)/\(_probes))"
	_checkMsg: [
		if parameter.statusCheck == _|_ {""},
		if _tripped {", health check failed (\(_passed)/\(_probes) passed)"},
		", \(_held)",
	][0]

	_of: [if _base > 0 {" of \(_base)"}, ""][0]
	_for: [if !_kill {" for \(parameter.duration)"}, ""][0]
	_back: [if _allReady {"all \(_base)"}, "\(_readyNow) of \(_base)"][0]
	_what: [
		if _kill {"\(_who): \(_fault.desc) on \(_injected)\(_of) pods, \(_back) ready again"},
		"\(_who): \(_fault.desc) on \(_injected)\(_of) pods\(_for)",
	][0]
	_hint: [
		if !_annotated {". Chaos Mesh injects only into namespaces annotated chaos-mesh.org/inject=enabled while the addon's filterNamespaces is on: kubectl annotate namespace \(_ns) chaos-mesh.org/inject=enabled"},
		"",
	][0]

	// The workflow engine runs each provider call once, as soon as its parameters are complete, and a default counts as
	// complete. So nothing below acts until every read has answered.
	_ready: pods.$returns != _|_ && namespace.$returns != _|_ && fault.$returns != _|_ && check.$returns != _|_ && events.$returns != _|_

	_start: _ready && !_found && len(_refusals) == 0 && _total > 0
	// Calls run in the order the engine finds them, top-level fields first, so every write is a top-level field written
	// above the wait or fail that ends the pass.
	if _start if parameter.statusCheck != _|_ {
		startCheck: kube.#Apply & {$params: _on & {value: {
			apiVersion: _api
			kind:       "StatusCheck"
			metadata:   _meta
			spec: {
				mode:                "Continuous"
				type:                "HTTP"
				duration:            parameter.duration
				intervalSeconds:     parameter.statusCheck.intervalSeconds
				timeoutSeconds:      parameter.statusCheck.timeoutSeconds
				failureThreshold:    parameter.statusCheck.failureThreshold
				recordsHistoryLimit: 1000
				http: {
					url:    parameter.statusCheck.url
					method: parameter.statusCheck.method
					criteria: {
						statusCode: parameter.statusCheck.statusCode
						if parameter.statusCheck.expression != _|_ {expression: parameter.statusCheck.expression}
					}
				}
			}
		}}}
	}
	if _start {
		startFault: kube.#Apply & {$params: _on & {value: {
			apiVersion: _api
			kind:       _fault.kind
			metadata: {
				_meta
				annotations: "chaos-mesh.oam.dev/pods": "\(_total)"
			}
			spec: _spec
		}}}
	}

	_outcome: [
		if len(_refusals) > 0 {fail: _refusals[0]},
		if !_ready {{}},
		if !_found && _total == 0 {fail: "\(_who): no pods in \(_ns) match \(_matching)"},
		if _found if fault.$returns.value.metadata.deletionTimestamp != _|_ {
			wait: "Waiting for \(_name), from an earlier run of this step, to be removed: Chaos Mesh is recovering it"
		},
		if !_found {wait: "Starting \(_fault.desc) on \(_scope) of \(_who)\(_for)"},
		if _tripped && parameter.onFailure == "fail" {
			fail:  "\(_who): health check failed during \(_fault.desc) (\(_passed)/\(_probes) passed), so the fault was stopped"
			check: "failed"
		},
		if (*_cond.Selected.status | "") != "True" if len(_selectFailed) > 0 {
			fail: "\(_who): Chaos Mesh selected no pods for \(_fault.desc): \(_selectFailed[len(_selectFailed)-1])\(_hint)"
		},
		// Chaos Mesh writes every condition False as it starts, so Selected False means no pods only once the fault is over.
		if _stopped if (*_cond.Selected.status | "") == "False" {
			fail: "\(_who): Chaos Mesh selected no pods for \(_fault.desc)\([if _cond.Selected.reason != _|_ {": \(_cond.Selected.reason)"}, ""][0])\(_hint)"
		},
		if (*_cond.Selected.status | "") != "True" {
			wait: "Waiting for Chaos Mesh to select \(_who)'s pods for \(_fault.desc)\(_hint)"
		},
		// A pod Chaos Mesh never injected is never recovered either, so the fault's end settles it.
		if _stopped && _injected == 0 {
			fail: "\(_who): \(_fault.desc) reached no pods\([if _lastFailure != "" {": \(_lastFailure)"}, "\(_hint)"][0])"
		},
		if _recovered {
			done: "\(_what)\(_checkMsg)"
			check: [if parameter.statusCheck == _|_ {"none"}, if _tripped {"failed"}, "held"][0]
		},
		if (*_cond.AllInjected.status | "") != "True" {
			wait: "Injecting \(_fault.desc) into \(_who): \(_injected)\(_of) pods so far\([if _lastFailure != "" {"; Chaos Mesh reports: \(_lastFailure)"}, ""][0])"
		},
		{wait: "\(_what)\(_checkMsg)"},
	][0]

	// Whatever the outcome, the fault and its check go once the step ends: Chaos Mesh recovers a fault before it lets
	// the object go.
	_ends: _ready && _found && (_outcome.done != _|_ || _outcome.fail != _|_)
	if _ends if parameter.statusCheck != _|_ {
		removeCheck: kube.#Delete & {$params: _on & {value: {apiVersion: _api, kind: "StatusCheck", metadata: {name: _name, namespace: _ns}}}}
	}
	if _ends {
		removeFault: kube.#Delete & {$params: _on & {value: {apiVersion: _api, kind: _fault.kind, metadata: {name: _name, namespace: _ns}}}}
	}

	// Declared, so _cleaned can name them.
	removeFault?: _
	removeCheck?: _
	// Empty, but read from the clean-up calls, so the step's last word waits for them to run.
	_cleaned: [
		if _ends {strings.TrimPrefix(removeFault.$params.value.metadata.name, _name) + [
			if parameter.statusCheck != _|_ {strings.TrimPrefix(removeCheck.$params.value.metadata.name, _name)},
			"",
		][0]},
		"",
	][0]
	if _outcome.fail != _|_ {
		failed: builtin.#Fail & {$params: message: _outcome.fail + _cleaned}
	}

	// A step with nothing to say would pass, so a state it can't make sense of fails it instead.
	if _outcome == _|_ {
		broken: builtin.#Fail & {$params: message: "\(_who): the step couldn't read the fault's state from what Kubernetes returned for \(_name) in \(_ns)\([if _ready {""}, ""][0])"}
	}
	if _outcome.wait != _|_ {
		wait: builtin.#ConditionalWait & {$params: {continue: false, message: _outcome.wait}}
	}
	if _outcome.done != _|_ {
		done: builtin.#Message & {$params: message: _outcome.done + _cleaned}
	}

	// What later steps can read through outputs.
	message: [if _outcome.done != _|_ {_outcome.done}, if _outcome.fail != _|_ {_outcome.fail}, _outcome.wait][0]
	injected: _injected
	checkResult: [if _outcome.check != _|_ {_outcome.check}, if parameter.statusCheck == _|_ {"none"}, "pending"][0]

	parameter: {
		// +usage=The fault to run against the pods
		// +ui:label=Fault
		// +ui:oneOf
		fault: close({
			// +usage=Kill pods or containers, or make pods fail
			// +ui:label=Pod
			pod: {
				// +usage=pod-kill deletes the pods (their controller makes new ones); pod-failure keeps them unavailable for the duration; container-kill kills the named containers
				// +ui:label=Action
				// +ui:optionLabel=pod-kill:Pod kill
				// +ui:optionLabel=pod-failure:Pod failure
				// +ui:optionLabel=container-kill:Container kill
				action: *"pod-kill" | "pod-failure" | "container-kill"
				// +usage=The containers to kill, for container-kill
				// +ui:label=Container Names
				containerNames?: [...string] & [_, ...]
				// +usage=Seconds each pod has to shut down, for pod-kill. Default: 0, killed at once
				// +ui:label=Grace Period
				gracePeriod?: int & >=0
			}
		}) | close({
			// +usage=Slow, drop, duplicate, corrupt or cut the pods' network traffic
			// +ui:label=Network
			network: {
				// +usage=What happens to the traffic
				// +ui:label=Action
				action: *"delay" | "loss" | "duplicate" | "corrupt" | "partition" | "bandwidth"
				// +usage=Which traffic: to (leaving the pods), from (arriving) or both. Default: to
				// +ui:label=Direction
				direction: *"to" | "from" | "both"
				if action == "delay" {
					// +usage=Added latency
					// +ui:label=Delay
					delay: {
						// +usage=Latency added to each packet, such as 200ms
						// +ui:label=Latency
						// +ui:placeholder=200ms
						latency: =~"^[0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h)$"
						// +usage=Variation in the latency, such as 50ms
						// +ui:label=Jitter
						// +ui:placeholder=50ms
						jitter?: =~"^[0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h)$"
						// +usage=How much each packet's delay follows the last one's, as a percentage
						// +ui:label=Correlation
						correlation?: =~"^[0-9]+(\\.[0-9]+)?$"
					}
				}
				if action == "loss" {
					// +usage=Packets dropped
					// +ui:label=Loss
					loss: {
						// +usage=Percentage of packets dropped
						// +ui:label=Loss
						loss: number & >0 & <=100
						// +usage=How much each packet's fate follows the last one's, as a percentage
						// +ui:label=Correlation
						correlation?: number & >=0 & <=100
					}
				}
				if action == "duplicate" {
					// +usage=Packets sent twice
					// +ui:label=Duplicate
					duplicate: {
						// +usage=Percentage of packets duplicated
						// +ui:label=Duplicate
						duplicate: number & >0 & <=100
						// +usage=How much each packet's fate follows the last one's, as a percentage
						// +ui:label=Correlation
						correlation?: number & >=0 & <=100
					}
				}
				if action == "corrupt" {
					// +usage=Packets corrupted
					// +ui:label=Corrupt
					corrupt: {
						// +usage=Percentage of packets corrupted
						// +ui:label=Corrupt
						corrupt: number & >0 & <=100
						// +usage=How much each packet's fate follows the last one's, as a percentage
						// +ui:label=Correlation
						correlation?: number & >=0 & <=100
					}
				}
				if action == "bandwidth" {
					// +usage=A bandwidth cap
					// +ui:label=Bandwidth
					bandwidth: {
						// +usage=The rate, such as 1mbps or 500kbps
						// +ui:label=Rate
						// +ui:placeholder=1mbps
						rate: =~"^[0-9]+(\\.[0-9]+)?(bps|kbps|mbps|gbps|tbps)$"
						// +usage=Bytes that may queue waiting to be sent. Default: 20971520
						// +ui:label=Limit
						limit: *20971520 | int & >0
						// +usage=Bytes that can be sent at once. Default: 10000
						// +ui:label=Buffer
						buffer: *10000 | int & >0
					}
				}

				// +usage=Limit the fault to traffic between the pods and other pods of this Application, rather than all their traffic. A partition needs this or externalTargets
				// +ui:label=Target
				target?: {
					// +usage=Only the target pods of this component
					// +ui:label=Component
					component?: string & !=""
					// +usage=Only target pods with these labels as well
					// +ui:label=Labels
					labels?: [string]: string
					// +usage=How many of the target pods
					// +ui:label=Mode
					mode: *"all" | "one" | "fixed" | "fixed-percent" | "random-max-percent"
					// +usage=How many target pods, or what percentage, with mode fixed, fixed-percent or random-max-percent
					// +ui:label=Value
					value?: (int & >=1) | (string & =~"^[1-9][0-9]*$")
				}
				// +usage=Hosts or IP ranges outside the cluster to limit the fault to, such as a database or an API the pods call
				// +ui:label=External Targets
				// +ui:placeholder=api.example.com
				externalTargets?: [...string] & [_, ...]
			}
		}) | close({
			// +usage=Load the pods' CPU or memory
			// +ui:label=Stress
			stress: {
				// +usage=CPU load
				// +ui:label=CPU
				cpu?: {
					// +usage=Threads loading the CPU. Default: 1
					// +ui:label=Workers
					workers: *1 | int & >=1
					// +usage=Percentage of a CPU each worker uses. Default: 100
					// +ui:label=Load
					load: *100 | int & >=1 & <=100
				}
				// +usage=Memory held
				// +ui:label=Memory
				memory?: {
					// +usage=Threads holding memory. Default: 1
					// +ui:label=Workers
					workers: *1 | int & >=1
					// +usage=Memory each worker holds, such as 256MB, or a percentage of the total, such as 50%
					// +ui:label=Size
					// +ui:placeholder=256MB
					size: =~"^[0-9]+(B|KB|MB|GB|%)$"
				}
				// +usage=The containers to stress. Default: the first container of each pod
				// +ui:label=Container Names
				containerNames?: [...string] & [_, ...]
			}
		}) | close({
			// +usage=Abort, delay or rewrite the HTTP requests or responses a pod serves
			// +ui:label=HTTP
			http: {
				// +usage=Requests arriving at the pods, or the responses they send back
				// +ui:label=Target
				target: *"Request" | "Response"
				// +usage=The port the pods serve HTTP on
				// +ui:label=Port
				port: int & >=1 & <=65535
				// +usage=The URL path to affect, with * as a wildcard. Default: every path
				// +ui:label=Path
				// +ui:placeholder=/api/*
				path: *"*" | string & !=""
				// +usage=Only requests with this method. Default: every method
				// +ui:label=Method
				method?: "GET" | "POST" | "PUT" | "PATCH" | "DELETE" | "HEAD" | "OPTIONS"
				// +usage=What happens: abort drops the connection, delay holds it, replace rewrites it
				// +ui:label=Action
				action: *"abort" | "delay" | "replace"
				if action == "delay" {
					// +usage=How long each request or response is held, such as 2s
					// +ui:label=Delay
					// +ui:placeholder=2s
					delay: =~"^[0-9]+(\\.[0-9]+)?(ms|s|m)$"
				}
				if action == "replace" {
					// +usage=What to rewrite
					// +ui:label=Replace
					replace: {
						// +usage=The status code to answer with instead, such as 503
						// +ui:label=Status Code
						code?: int & >=100 & <=599
						// +usage=Headers to set
						// +ui:label=Headers
						headers?: [string]: string
					}
				}
			}
		}) | close({
			// +usage=Any other Chaos Mesh fault, written as its spec
			// +ui:label=Custom
			// +ui:advanced
			custom: {
				// +usage=The kind of fault
				// +ui:label=Kind
				kind: "IOChaos" | "TimeChaos" | "DNSChaos" | "JVMChaos" | "KernelChaos" | "BlockChaos"
				// +usage=The fault's spec as Chaos Mesh documents it, without selector, mode, value or duration, which the step sets
				// +ui:label=Spec
				// +ui:type=YAML
				spec: {...}
			}
		})
		// +usage=Only pods of this component. Default: every pod of the Application
		// +ui:label=Component
		component?: string & !=""
		// +usage=Only pods that also carry these labels. They narrow the Application's pods, never reach past them
		// +ui:label=Labels
		labels?: [string]: string
		// +usage=How many of the matching pods: one at random, all of them, a fixed number, a fixed percentage, or up to a percentage at random
		// +ui:label=Mode
		// +ui:optionLabel=one:One pod
		// +ui:optionLabel=all:All pods
		// +ui:optionLabel=fixed:Fixed number
		// +ui:optionLabel=fixed-percent:Fixed percentage
		// +ui:optionLabel=random-max-percent:Up to a percentage
		mode: *"one" | "all" | "fixed" | "fixed-percent" | "random-max-percent"
		// +usage=How many pods with mode fixed, or the percentage with fixed-percent and random-max-percent
		// +ui:label=Value
		// +ui:placeholder=50
		value?: (int & >=1) | (string & =~"^[1-9][0-9]*$")
		// +usage=How long the fault lasts, such as 2m. A pod or container kill is over at once: the step passes once the pods are ready again, and a statusCheck keeps checking for this long. Default: 1m
		// +ui:label=Duration
		// +ui:type=Duration
		duration: *"1m" | =~"^([0-9]+(\\.[0-9]+)?(ms|s|m|h))+$"
		// +usage=An HTTP check Chaos Mesh runs for as long as the fault does. The step fails, and the fault stops, once it fails failureThreshold times in a row
		// +ui:label=Health Check
		statusCheck?: {
			// +usage=The URL to check, as Chaos Mesh's controller reaches it, such as the component's Service
			// +ui:label=URL
			// +ui:placeholder=http://web.shop.svc:8000/healthz
			url: =~"^https?://[^\\s]+$"
			// +usage=The request method. Default: GET
			// +ui:label=Method
			method: *"GET" | "POST"
			// +usage=The status code that counts as healthy, or a range such as 200-399. Default: 200
			// +ui:label=Status Code
			statusCode: *"200" | =~"^[1-5][0-9]{2}(-[1-5][0-9]{2})?$"
			// +usage=A CEL expression over the JSON response as response, which must also hold, such as double(response.data.result[0].value[1]) < 0.05 against a Prometheus query
			// +ui:advanced
			// +ui:label=Expression
			expression?: string & !=""
			// +usage=Seconds between checks. Default: 5
			// +ui:label=Interval Seconds
			intervalSeconds: *5 | int & >=1
			// +usage=Seconds each check may take. Default: 2
			// +ui:label=Timeout Seconds
			timeoutSeconds: *2 | int & >=1
			// +usage=Failed checks in a row that fail the step. Default: 3
			// +ui:label=Failure Threshold
			failureThreshold: *3 | int & >=1
		}
		// +usage=What a failed health check does: fail stops the fault and fails the step; warn lets the fault run its course, then passes the step and says so in its message. Default: fail
		// +ui:label=On Failure
		onFailure: *"fail" | "warn"
		// +usage=The cluster the Application's pods run on, where Chaos Mesh runs too. Default: local, the hub
		// +ui:label=Cluster
		// +ui:optionsFrom=clusters
		cluster: *"local" | string & !=""
	}
}
