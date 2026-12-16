import (
	"list"
	"strings"
)

pipeline: {
	type:        "component"
	description: "Sends the namespace's logs, read by the fluent-bit addon's agents, to sinks of the team's own, with credentials from Secrets in the namespace, and drops or throttles them before every output, the platform's included."
	attributes: {
		workload: definition: {apiVersion: "fluentbit.fluent.io/v1alpha2", kind: "FluentBitConfig"}
		status: {
			// The operator writes no status on any of them: once applied, the agents take them up at their next reload.
			healthPolicy: "isHealth: true"
			customStatus: #"""
				import "strings"

				_sinks: [for s in *parameter.sinks | [] {s.name}]
				_to: [if len(_sinks) > 0 {"to \(strings.Join(_sinks, ", "))"}, "to the platform's outputs only"][0]
				message: "Sending the namespace's logs \(_to). The Fluent Operator reports nothing back: kubectl -n fluent logs deploy/fluent-operator names a sink it skipped, such as one whose Secret is missing"
				"""#
			details: #"""
				import "strings"

				sinks: strings.Join([for s in *parameter.sinks | [] {s.name}], ", ")
				"""#
		}
	}
}

template: {
	let Name = context.name
	let Labels = {"fluent-bit.addons.oam.dev/pipeline-name": Name}
	let Mine = {matchLabels: Labels}

	// The credentials each type takes, by the operator's field for each.
	_fields: {
		loki: {httpUser: "httpUser", httpPassword: "httpPassword", bearerToken: "bearerToken", tenantID: "tenantID"}
		opentelemetry: {httpUser: "httpUser", httpPassword: "httpPassword"}
		elasticsearch: {httpUser: "httpUser", httpPassword: "httpPassword"}
		opensearch: {httpUser: "httpUser", httpPassword: "httpPassword"}
		http: {httpUser: "httpUser", httpPassword: "httpPassword"}
		splunk: {splunkToken: "splunkToken"}
		datadog: {apiKey: "apikey"}
		forward: {username: "username", password: "password"}
	}
	_plugin: {
		loki:          "loki"
		opentelemetry: "opentelemetry"
		elasticsearch: "es"
		opensearch:    "opensearch"
		http:          "http"
		splunk:        "splunk"
		datadog:       "datadog"
		forward:       "forward"
	}
	_port: {loki: 3100, opentelemetry: 4318, elasticsearch: 9200, opensearch: 9200, http: 80, splunk: 8088, forward: 24224}

	_sinks: *parameter.sinks | []
	_names: [for s in _sinks {s.name}]
	errs: [
		for i, n in _names if list.Contains(list.Slice(_names, 0, i), n) {"sinks names \(n) more than once"},
		for s in _sinks if s.type != "datadog" if s.host == _|_ {"sink \(s.name) needs a host"},
		for s in _sinks if s.credentials != _|_ for k, _ in s.credentials.keys if _fields[s.type][k] == _|_ {
			"sink \(s.name): a \(s.type) sink takes credentials \(strings.Join([for f, _ in _fields[s.type] {f}], ", ")), not \(k)"
		},
		for s in _sinks if s.headers != _|_ for h, _ in s.headers if h =~ "(?i)(authorization|token|secret|password|api-?key|cookie)" {
			"sink \(s.name): headers \(h) is a credential, which can't come from a Secret in a header: use credentials.keys, or a sink that takes them"
		},
	]

	output: {
		apiVersion: "fluentbit.fluent.io/v1alpha2"
		kind:       "FluentBitConfig"
		metadata: {
			name: Name
			// The label the agents' namespaced config selector reads.
			labels: Labels & {"fluent-bit.addons.oam.dev/pipeline": "true"}
		}
		// Every selector is set: an empty one selects everything in the namespace.
		spec: {
			filterSelector:                 Mine
			outputSelector:                 Mine
			parserSelector:                 Mine
			clusterParserSelector:          Mine
			multilineParserSelector:        Mine
			clusterMultilineParserSelector: Mine
		}
	}

	_levels: [if parameter.drop != _|_ if parameter.drop.levels != _|_ {[for l in parameter.drop.levels {strings.ToLower(l)}]}, []][0]
	_paths: [if parameter.drop != _|_ if parameter.drop.paths != _|_ {parameter.drop.paths}, []][0]
	_filters: [
		if len(_levels) > 0 {grep: exclude: "level ^(?i:\(strings.Join(_levels, "|")))$"},
		if len(_paths) > 0 {grep: exclude: "log (?:\(strings.Join([for p in _paths {strings.Replace(p, ".", "\\.", -1)}], "|")))"},
		if parameter.throttle != _|_ {throttle: {
			rate:        parameter.throttle.rate
			window:      parameter.throttle.window
			interval:    parameter.throttle.interval
			printStatus: true
		}},
	]

	outputs: {
		if len(_filters) > 0 {
			filter: {
				apiVersion: "fluentbit.fluent.io/v1alpha2"
				kind:       "Filter"
				metadata: {name: Name, labels: Labels}
				spec: {
					match:   "kube.*"
					filters: _filters
				}
			}
		}
		for s in _sinks {
			"sink-\(s.name)": {
				apiVersion: "fluentbit.fluent.io/v1alpha2"
				kind:       "Output"
				metadata: {name: "\(Name)-\(s.name)", labels: Labels}
				spec: {
					match: "kube.*"
					(_plugin[s.type]): {
						if s.type == "datadog" {
							host:     *s.host | "http-intake.logs.datadoghq.com"
							tls:      true
							compress: "gzip"
							if s.service != _|_ {dd_service: s.service}
							dd_source: "kubernetes"
							if s.tags != _|_ {dd_tags: s.tags}
						}
						if s.type != "datadog" {
							host: s.host
							port: *s.port | _port[s.type]
							if s.tls {tls: verify: true}
						}
						if s.type == "loki" {
							if s.path != _|_ {uri: s.path}
							labels: *s.labels | [
								"namespace=$kubernetes['namespace_name']",
								"app=$kubernetes['labels']['app.oam.dev/name']",
								"component=$kubernetes['labels']['app.oam.dev/component']",
							]
							lineFormat: "json"
						}
						if s.type == "opentelemetry" {
							logsUri: *s.path | "/v1/logs"
							if s.headers != _|_ {header: s.headers}
						}
						if s.type == "http" {
							uri:    *s.path | "/"
							format: "json_lines"
							if s.headers != _|_ {headers: s.headers}
						}
						if s.type == "elasticsearch" || s.type == "opensearch" {
							index: *s.index | "fluent-bit"
							suppressTypeName: [if s.type == "elasticsearch" {"On"}, true][0]
							replaceDots: true
						}
						if s.type == "splunk" if s.index != _|_ {eventIndex: s.index}
						if s.credentials != _|_ for k, ref in s.credentials.keys if _fields[s.type][k] != _|_ {
							(_fields[s.type][k]): valueFrom: secretKeyRef: {name: s.credentials.secret, key: ref}
						}
					}
				}
			}
		}
	}

	parameter: {
		// +usage=Where the namespace's logs go, as well as to the platform's outputs. Each is one Fluent Bit output, sending every pod's logs in the namespace, and none of any other's
		// +ui:label=Sinks
		// +ui:rowKey=name
		// +ui:itemLabel=name
		sinks?: [...{
			// +usage=Names the sink
			// +ui:label=Name
			// +ui:placeholder=opensearch
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,30}$"
			// +usage=Where it sends: loki, opentelemetry (OTLP over HTTP), elasticsearch, opensearch, http (JSON lines to any endpoint), splunk (HTTP Event Collector), datadog or forward (to Fluentd, Fluent Bit or Vector)
			// +ui:label=Type
			// +ui:optionLabel=loki:Loki
			// +ui:optionLabel=opentelemetry:OpenTelemetry
			// +ui:optionLabel=elasticsearch:Elasticsearch
			// +ui:optionLabel=opensearch:OpenSearch
			// +ui:optionLabel=http:HTTP
			// +ui:optionLabel=splunk:Splunk
			// +ui:optionLabel=datadog:Datadog
			// +ui:optionLabel=forward:Forward
			type: *"loki" | "opentelemetry" | "elasticsearch" | "opensearch" | "http" | "splunk" | "datadog" | "forward"
			// +usage=Host to send to. Default for datadog: http-intake.logs.datadoghq.com
			// +ui:label=Host
			// +ui:placeholder=search.payments.internal
			host?: =~"^[A-Za-z0-9]([-.A-Za-z0-9]*[A-Za-z0-9])?$"
			if type != "datadog" {
				// +usage=Port to send to. Default: the type's own, 3100 for loki, 4318 for opentelemetry, 9200 for elasticsearch and opensearch, 8088 for splunk, 24224 for forward, 80 for http
				// +ui:label=Port
				port?: int & >=1 & <=65535
				// +usage=Connect over TLS, checking the server's certificate
				// +ui:label=TLS
				tls: *false | bool
			}
			if type == "loki" || type == "http" || type == "opentelemetry" {
				// +usage=Path to send to. Default: /loki/api/v1/push for loki, /v1/logs for opentelemetry, / for http
				// +ui:label=Path
				// +ui:placeholder=/v1/logs
				path?: =~"^/[-A-Za-z0-9/_.~]*$"
			}
			if type == "elasticsearch" || type == "opensearch" || type == "splunk" {
				// +usage=Index to write to. Default: fluent-bit for elasticsearch and opensearch, the token's own for splunk
				// +ui:label=Index
				index?: =~"^[a-z0-9][-_.a-z0-9]*$"
			}
			if type == "loki" {
				// +usage=Loki labels, as name=value, where a value may read the record, such as app=$kubernetes['labels']['app']. Default: namespace, app and component, from the pod's namespace and its KubeVela labels
				// +ui:label=Labels
				labels?: [...=~#"^[A-Za-z_][A-Za-z0-9_]*=(\$[A-Za-z_][A-Za-z0-9_]*(\['[-A-Za-z0-9_./]+'\])*|[-A-Za-z0-9_./]+)$"#]
			}
			if type == "opentelemetry" || type == "http" {
				// +usage=Request headers that are not credentials, such as a tenant name. A header can't come from a Secret, so a credential header is refused
				// +ui:label=Headers
				headers?: [=~"^[A-Za-z0-9][-A-Za-z0-9]*$"]: =~"^[^$\n]*$"
			}
			if type == "datadog" {
				// +usage=Service name each log carries in Datadog
				// +ui:label=Service
				service?: =~"^[-A-Za-z0-9_:,./]+$"
				// +usage=Tags each log carries in Datadog, comma separated, such as env:prod,team:payments
				// +ui:label=Tags
				tags?: =~"^[-A-Za-z0-9_:,./]+$"
			}

			// +usage=A Secret in this namespace holding the sink's credentials, and which of its keys holds each
			// +ui:label=Credentials
			credentials?: {
				// +usage=The Secret, in the Application's namespace. While it, or a key, is missing, the sink sends nothing
				// +ui:label=Secret
				secret: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
				// +usage=For each credential the type takes, the Secret's key holding it: httpUser and httpPassword (loki, opentelemetry, elasticsearch, opensearch, http), bearerToken and tenantID (loki), splunkToken (splunk), apiKey (datadog), username and password (forward)
				// +ui:label=Keys
				keys: [=~"^(httpUser|httpPassword|bearerToken|tenantID|splunkToken|apiKey|username|password)$"]: =~"^[-._a-zA-Z0-9]+$"
			}
		}]
		// +usage=Drop these lines of every pod in the namespace before any output sees them, the platform's included. For one component's, use the fluent-bit/v1alpha1/logs trait
		// +ui:label=Drop
		drop?: {
			// +usage=Lines whose level field is one of these, in any case, such as debug
			// +ui:label=Levels
			// +ui:placeholder=debug
			levels?: [...=~"^[A-Za-z]+$"]
			// +usage=Lines containing one of these paths, such as /healthz
			// +ui:label=Paths
			// +ui:placeholder=/healthz
			paths?: [...=~"^/[-A-Za-z0-9/_.]*$"]
		}
		// +usage=Cap how many lines a second the namespace sends, averaged over a window, dropping the rest, so one noisy pod can't flood the outputs
		// +ui:advanced
		// +ui:label=Throttle
		throttle?: {
			// +usage=Lines a second, on average
			// +ui:label=Rate
			// +ui:placeholder=1000
			rate: int & >=1
			// +usage=How many intervals the average is taken over
			// +ui:label=Window
			window: *5 | int & >=1
			// +usage=How long each interval is, such as 1s or 1m
			// +ui:label=Interval
			interval: *"1s" | =~"^[1-9][0-9]*[smhd]$"
		}
	}
}
