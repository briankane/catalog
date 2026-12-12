package main

import (
	"list"
	"strings"
)

// The Alloy configs the addon generates from its parameters: _alloyConfig for the agent on every node, _eventsConfig
// for the one alloy-events replica. Each sink signs in with environment variables the charts read from the credentials
// Secret (_sinkEnv), and every signal is labelled with the cluster's name from CLUSTER_NAME, which a relabel drops when
// it's empty.

// The sinks that sign in, by the prefix of their keys in the credentials Secret and their environment variables.
_sinks: {
	if parameter.logs.collect != "off" || parameter.events {loki: parameter.logs.loki.auth}
	if parameter.traces != _|_ {traces: parameter.traces.auth}
	if parameter.profiles != _|_ {profiles: parameter.profiles.auth}
	if parameter.metrics != _|_ {metrics: parameter.metrics.auth}
}

// _sinkEnv are the agent's environment variables for one set of sinks, each optional, so Alloy starts before the Secret
// exists.
_sinkEnv: {
	_for: {...}
	out: [for s, auth in _for if auth != "none" for k in [if auth == "basic" for x in ["username", "password"] {x}, if auth == "bearer" {"token"}] {
		name: strings.ToUpper("\(s)_\(k)")
		valueFrom: secretKeyRef: {name: parameter.credentialsSecret, key: "\(s)-\(k)", optional: true}
	}]
}

// _auth is the sign-in block for a sink whose auth is basic or bearer, indented for an endpoint.
_auth: {
	_sink: string
	_mode: string
	_in:   *"\t\t" | string
	out: [
		if _mode == "basic" {"""
			\(_in)basic_auth {
			\(_in)	username = sys.env("\(strings.ToUpper(_sink))_USERNAME")
			\(_in)	password = sys.env("\(strings.ToUpper(_sink))_PASSWORD")
			\(_in)}
			"""},
		if _mode == "bearer" {"\(_in)bearer_token = sys.env(\"\(strings.ToUpper(_sink))_TOKEN\")"},
	]
}

// Relabel rules setting a label from a discovered pod's metadata.
_rule: {
	_from: [...string]
	_to: string
	_sep: *"" | string
	_regex: *"" | string
	_replacement: *"" | string
	_action: *"" | string
	_in: *"\t" | string
	let From = strings.Join([for f in _from {"\"\(f)\""}], ", ")
	out: strings.Join([
		"\(_in)rule {",
		if len(_from) > 0 {"\(_in)	source_labels = [\(From)]"},
		if _sep != "" {"\(_in)	separator     = \"\(_sep)\""},
		if _regex != "" {"\(_in)	regex         = \"\(_regex)\""},
		if _to != "" {"\(_in)	target_label  = \"\(_to)\""},
		if _replacement != "" {"\(_in)	replacement   = \(_replacement)"},
		if _action != "" {"\(_in)	action        = \"\(_action)\""},
		"\(_in)}",
	], "\n")
}

// The labels every pod's lines carry, from its discovered metadata: its namespace (in logs.namespaceLabel), pod,
// container, its KubeVela app, and a job of namespace/component, or namespace/container for a pod no component made.
_podLabels: [
	(_rule & {_from: ["__meta_kubernetes_namespace"], _to: parameter.logs.namespaceLabel}).out,
	(_rule & {_from: ["__meta_kubernetes_pod_name"], _to: "pod"}).out,
	(_rule & {_from: ["__meta_kubernetes_pod_container_name"], _to: "container"}).out,
	(_rule & {_from: ["__meta_kubernetes_pod_label_app_oam_dev_name"], _to: "app"}).out,
	(_rule & {_from: ["__meta_kubernetes_namespace", "__meta_kubernetes_pod_container_name"], _sep: "/", _to: "job"}).out,
	(_rule & {_from: ["__meta_kubernetes_namespace", "__meta_kubernetes_pod_label_app_oam_dev_component"], _sep: "/", _regex: "(.+/.+)", _to: "job"}).out,
]

// The cluster label, dropped where CLUSTER_NAME is empty.
_clusterRule: {
	_in: *"\t" | string
	out: (_rule & {_to: "cluster", _replacement: "sys.env(\"CLUSTER_NAME\")", "_in": _in}).out
}

_lokiWrite: strings.Join([
	"""
		loki.relabel "cluster" {
			forward_to = [loki.write.loki.receiver]
		\((_clusterRule).out)
		}

		loki.write "loki" {
			endpoint {
				url = "\(parameter.logs.loki.url)"
		""",
	if parameter.logs.loki.tenantID != _|_ {"\t\ttenant_id = \"\(parameter.logs.loki.tenantID)\""},
	for a in (_auth & {_sink: "loki", _mode: parameter.logs.loki.auth}).out {a},
	"""
			}
		}
		""",
], "\n")

// The pods on this node, for file tailing and profiles.
_nodePods: """
	discovery.kubernetes "pods" {
		role = "pod"
		selectors {
			role  = "pod"
			field = "spec.nodeName=" + sys.env("HOSTNAME")
		}
	}
	"""

// Every pod's files on this node, tailed from /var/log/pods.
_fileLogs: """
	discovery.relabel "pod_logs" {
		targets = discovery.kubernetes.pods.targets
	\(strings.Join(_podLabels, "\n"))
	\((_rule & {_from: ["__meta_kubernetes_pod_uid", "__meta_kubernetes_pod_container_name"], _sep: "/", _to: "__path__", _replacement: "\"/var/log/pods/*$1/*.log\""}).out)
	}

	local.file_match "pod_logs" {
		path_targets = discovery.relabel.pod_logs.output
	}

	loki.source.file "pod_logs" {
		targets    = local.file_match.pod_logs.targets
		forward_to = [loki.process.pod_logs.receiver]
	}

	loki.process "pod_logs" {
		stage.cri { }
		// One stream per container, not per log file.
		stage.label_drop {
			values = ["filename"]
		}
		forward_to = [loki.relabel.cluster.receiver]
	}
	"""

// The pods PodLogs objects select, read through the API by the Alloy each is shared to. A PodLogs object reads only its
// own namespace's pods, and the labels naming where a line came from are set from the pod, whatever its relabelings
// say.
_selectedLogs: """
	loki.source.podlogs "pod_logs" {
		forward_to                 = [loki.relabel.pod_logs.receiver]
		preserve_discovered_labels = true
		clustering {
			enabled = true
		}
	}

	loki.relabel "pod_logs" {
		forward_to = [loki.relabel.cluster.receiver]
	\(strings.Join([
		(_rule & {_from: ["__meta_kubernetes_namespace"], _to: "__meta_kubernetes_podlogs_namespace", _action: "keepequal"}).out,
		if parameter.logs.namespaceLabel != "namespace" {(_rule & {_regex: "namespace", _to: "", _action: "labeldrop"}).out},
		for l in list.Slice(_podLabels, 0, 4) {l},
		(_rule & {_regex: "__meta_.*", _to: "", _action: "labeldrop"}).out,
	], "\n"))
	}
	"""

// Each profile type, by the name the profiles trait writes in its annotations and the one pyroscope.scrape takes.
_profileTypes: {
	cpu:       "process_cpu"
	memory:    "memory"
	goroutine: "goroutine"
	block:     "block"
	mutex:     "mutex"
	fgprof:    "fgprof"
}

// One scrape per profile type, of the running pods on this node whose annotations ask for it, at the port they name.
_profiles: strings.Join([
	"""
		discovery.relabel "profile_pods" {
			targets = discovery.kubernetes.pods.targets
		\(strings.Join([
			(_rule & {_from: ["__meta_kubernetes_pod_phase"], _regex: "Pending|Succeeded|Failed", _to: "", _action: "drop"}).out,
			(_rule & {_from: ["__meta_kubernetes_namespace"], _to: "namespace"}).out,
			(_rule & {_from: ["__meta_kubernetes_pod_name"], _to: "pod"}).out,
			(_rule & {_from: ["__meta_kubernetes_namespace", "__meta_kubernetes_pod_container_name"], _sep: "/", _to: "service_name"}).out,
			(_rule & {_from: ["__meta_kubernetes_namespace", "__meta_kubernetes_pod_label_app_oam_dev_component"], _sep: "/", _regex: "(.+/.+)", _to: "service_name"}).out,
			(_clusterRule).out,
		], "\n"))
		}
		""",
	for t, p in _profileTypes {
		let A = "__meta_kubernetes_pod_annotation_profiles_grafana_com_\(t)"
		"""
			discovery.relabel "profiles_\(t)" {
				targets = discovery.relabel.profile_pods.output
			\((_rule & {_from: ["\(A)_scrape"], _regex: "true", _to: "", _action: "keep"}).out)
			\((_rule & {_from: ["__meta_kubernetes_pod_ip", "\(A)_port"], _sep: ";", _regex: "(.+);([0-9]+)", _to: "__address__", _replacement: "\"$1:$2\""}).out)
			}

			pyroscope.scrape "\(t)" {
				targets    = discovery.relabel.profiles_\(t).output
				forward_to = [pyroscope.write.pyroscope.receiver]
				profiling_config {
			\(strings.Join([for x, q in _profileTypes {"\t\tprofile.\(q) { enabled = \([if x == t {"true"}, "false"][0]) }"}], "\n"))
				}
			}
			"""
	},
	strings.Join([
		"""
			pyroscope.write "pyroscope" {
				endpoint {
					url = "\(parameter.profiles.url)"
			""",
		if parameter.profiles.tenantID != _|_ {"\t\theaders = {\"X-Scope-OrgID\" = \"\(parameter.profiles.tenantID)\"}"},
		for a in (_auth & {_sink: "profiles", _mode: parameter.profiles.auth}).out {a},
		"""
				}
			}
			""",
	], "\n"),
], "\n\n")

// OTLP from the apps on this node, with each span's pod found by the address it came from, to the traces endpoint.
_traces: {
	let T = parameter.traces
	let Exporter = [if T.protocol == "grpc" {"otlp"}, "otlphttp"][0]
	let Auth = [if T.auth == "basic" {"otelcol.auth.basic.traces.handler"}, if T.auth == "bearer" {"otelcol.auth.bearer.traces.handler"}, ""][0]
	out: strings.Join([
		"""
			otelcol.receiver.otlp "apps" {
				grpc {
					endpoint = "0.0.0.0:4317"
				}
				http {
					endpoint = "0.0.0.0:4318"
				}
				output {
					traces = [otelcol.processor.k8sattributes.apps.input]
				}
			}

			otelcol.processor.k8sattributes "apps" {
				extract {
					metadata = ["k8s.namespace.name", "k8s.pod.name", "k8s.deployment.name", "k8s.statefulset.name", "k8s.daemonset.name", "k8s.node.name"]
				}
				filter {
					node = sys.env("HOSTNAME")
				}
				output {
					traces = [otelcol.processor.transform.cluster.input]
				}
			}

			otelcol.processor.transform "cluster" {
				error_mode = "ignore"
				trace_statements {
					context    = "resource"
					statements = ["set(attributes[\\"k8s.cluster.name\\"], \\"" + sys.env("CLUSTER_NAME") + "\\") where \\"" + sys.env("CLUSTER_NAME") + "\\" != \\"\\""]
				}
				output {
					traces = [otelcol.processor.batch.apps.input]
				}
			}

			otelcol.processor.batch "apps" {
				output {
					traces = [otelcol.exporter.\(Exporter).traces.input]
				}
			}
			""",
		if T.auth == "basic" {"""
			otelcol.auth.basic "traces" {
				username = sys.env("TRACES_USERNAME")
				password = sys.env("TRACES_PASSWORD")
			}
			"""},
		if T.auth == "bearer" {"""
			otelcol.auth.bearer "traces" {
				token = sys.env("TRACES_TOKEN")
			}
			"""},
		strings.Join([
			"""
				otelcol.exporter.\(Exporter) "traces" {
					client {
						endpoint = "\(T.url)"
				""",
			if Auth != "" {"\t\tauth     = \(Auth)"},
			if T.insecure {"""
						tls {
							insecure = true
						}
				"""},
			"""
					}
				}
				""",
		], "\n"),
	], "\n\n")
}

// Every ServiceMonitor and PodMonitor, their targets shared between the agents, remote-written.
_metrics: strings.Join([
	"""
		prometheus.operator.servicemonitors "monitors" {
			forward_to = [prometheus.relabel.cluster.receiver]
			clustering {
				enabled = true
			}
		}

		prometheus.operator.podmonitors "monitors" {
			forward_to = [prometheus.relabel.cluster.receiver]
			clustering {
				enabled = true
			}
		}

		prometheus.relabel "cluster" {
			forward_to = [prometheus.remote_write.metrics.receiver]
		\((_clusterRule).out)
		}

		prometheus.remote_write "metrics" {
			endpoint {
				url = "\(parameter.metrics.url)"
		""",
	for a in (_auth & {_sink: "metrics", _mode: parameter.metrics.auth}).out {a},
	"""
			}
		}
		""",
], "\n")

_logging: """
	logging {
		level  = "info"
		format = "logfmt"
	}
	"""

_alloyConfig: strings.Join([
	_logging,
	if parameter.logs.collect == "all" || parameter.profiles != _|_ {_nodePods},
	if parameter.logs.collect == "all" {_fileLogs},
	if parameter.logs.collect == "selected" {_selectedLogs},
	if parameter.logs.collect != "off" {_lokiWrite},
	if parameter.traces != _|_ {_traces.out},
	if parameter.profiles != _|_ {_profiles},
	if parameter.metrics != _|_ {_metrics},
], "\n\n") + "\n"

// Every event, kept in the namespace label the pod logs use.
_eventsConfig: strings.Join([
	_logging,
	[if parameter.logs.namespaceLabel != "namespace" {"""
		loki.source.kubernetes_events "events" {
			job_name   = "kubernetes-events"
			log_format = "json"
			forward_to = [loki.relabel.events.receiver]
		}

		loki.relabel "events" {
			forward_to = [loki.relabel.cluster.receiver]
		\((_rule & {_from: ["namespace"], _to: parameter.logs.namespaceLabel}).out)
		\((_rule & {_regex: "namespace", _to: "", _action: "labeldrop"}).out)
		}
		"""}, """
		loki.source.kubernetes_events "events" {
			job_name   = "kubernetes-events"
			log_format = "json"
			forward_to = [loki.relabel.cluster.receiver]
		}
		"""][0],
	_lokiWrite,
], "\n\n") + "\n"
