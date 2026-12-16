import "strings"

schedule: {
	type:        "trait"
	alias:       "Chaos schedule"
	description: "Runs a Chaos Mesh fault against this component's pods on a cron schedule, such as killing one pod every weekday morning: a standing game day. Each run is a fault of its own that Chaos Mesh recovers after its duration."
	attributes: {
		appliesToWorkloads: ["*"]
		// A Schedule beside the workload: the pods are untouched until it fires.
		podDisruptive: false
		// A Schedule has no conditions, so the trait is healthy once it exists. Each run's result is in the chaos-mesh
		// dashboard.
		status: {
			healthPolicy: "isHealth: true"
			customStatus: #"""
				_s: context.outputs.schedule
				_paused: *(_s.metadata.annotations["experiment.chaos-mesh.org/pause"] == "true") | false
				_last: [if _s.status.time != _|_ if _s.status.time != null {_s.status.time}, ""][0]
				_active: len(*_s.status.active | [])
				message: [
					if _paused {"Paused"},
					if _last == "" {"On \(_s.spec.schedule), not run yet"},
					"On \(_s.spec.schedule), last ran \(_last), \(_active) running",
				][0]
				"""#
			details: #"""
				_s: context.outputs.schedule
				schedule: _s.spec.schedule
				paused: *(_s.metadata.annotations["experiment.chaos-mesh.org/pause"] == "true") | false
				lastRun: [if _s.status.time != _|_ if _s.status.time != null {_s.status.time}, ""][0]
				running: len(*_s.status.active | [])
				"""#
		}
	}
}

template: {
	_ns:  context.namespace
	_app: context.appName

	// The pods a fault may touch: this component's own, in its namespace, narrowed by labels.
	_appLabels: {"app.oam.dev/name": _app, "app.oam.dev/component": context.name}
	_labels: {
		_appLabels
		if parameter.labels != _|_ for k, v in parameter.labels if _appLabels[k] == _|_ {(k): v}
	}
	_value: [if parameter.value != _|_ {"\(parameter.value)"}, ""][0]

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

	// The Schedule's field for each kind of fault.
	_field: {
		PodChaos:     "podChaos"
		NetworkChaos: "networkChaos"
		StressChaos:  "stressChaos"
		HTTPChaos:    "httpChaos"
		IOChaos:      "ioChaos"
		TimeChaos:    "timeChaos"
		DNSChaos:     "dnsChaos"
		JVMChaos:     "jvmChaos"
		KernelChaos:  "kernelChaos"
		BlockChaos:   "blockChaos"
	}
	// A killed pod or container needs no recovery, so those take no duration.
	_oneShot: [if _f.pod != _|_ if _f.pod.action != "pod-failure" {true}, false][0]

	errs: [
		for k in ["app.oam.dev/name", "app.oam.dev/component"] if parameter.labels != _|_ if parameter.labels[k] != _|_ {
			"labels can't set \(k): the trait always targets this component's pods"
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
				if k == "selector" || k == "remoteCluster" {"custom.spec can't set \(k): the trait always targets this component's pods in its own namespace"},
				"custom.spec can't set \(k): set it on the trait",
			][0]
		},
	]

	outputs: schedule: {
		apiVersion: "chaos-mesh.org/v1alpha1"
		kind:       "Schedule"
		metadata: {
			name:      "\(context.name)-chaos"
			namespace: _ns
			annotations: "experiment.chaos-mesh.org/pause": "\(parameter.paused)"
		}
		spec: {
			schedule:          parameter.schedule
			type:              _fault.kind
			concurrencyPolicy: parameter.concurrencyPolicy
			historyLimit:      parameter.historyLimit
			if parameter.startingDeadlineSeconds != _|_ {startingDeadlineSeconds: parameter.startingDeadlineSeconds}
			(_field[_fault.kind]): {
				for k, v in _fault.spec {(k): v}
				selector: {namespaces: [_ns], labelSelectors: _labels}
				mode: parameter.mode
				if _value != "" {value: _value}
				if !_oneShot {duration: parameter.duration}
			}
		}
	}

	parameter: {
		// +usage=When to run the fault, as a cron expression in the addon's timezone (UTC unless the addon sets another), such as 0 10 * * 1-5 for 10:00 every weekday
		// +ui:label=Schedule
		// +ui:type=Cron
		// +ui:placeholder=0 10 * * 1-5
		schedule: =~"^(@(yearly|annually|monthly|weekly|daily|midnight|hourly)|@every [0-9]+(ms|s|m|h)|([^\\s]+\\s+){4}[^\\s]+)$"
		// +usage=The fault each run applies to the component's pods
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
		// +usage=Only the component's pods that also carry these labels. They narrow its pods, never reach past them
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
		// +usage=How long each run's fault lasts, such as 5m. Pod kill and container kill take none. Default: 1m
		// +ui:label=Duration
		// +ui:type=Duration
		duration: *"1m" | =~"^([0-9]+(\\.[0-9]+)?(ms|s|m|h))+$"
		// +usage=Forbid skips a run while the last one's fault is still on; Allow starts it anyway. Default: Forbid
		// +ui:label=Concurrency Policy
		concurrencyPolicy: *"Forbid" | "Allow"
		// +usage=Past runs Chaos Mesh keeps as objects. Default: 3
		// +ui:label=History Limit
		historyLimit: *3 | int & >=1
		// +usage=Seconds a run may start late, after a missed time, before it is skipped. Default: no limit
		// +ui:advanced
		// +ui:label=Starting Deadline Seconds
		startingDeadlineSeconds?: int & >=0
		// +usage=Stop starting new runs, keeping the Schedule. A run already going finishes
		// +ui:label=Paused
		paused: *false | bool
	}
}
