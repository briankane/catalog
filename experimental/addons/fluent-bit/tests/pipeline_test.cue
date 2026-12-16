import "vela/test"

_pipeline: {
	definition: "fluent-bit/v1alpha1/pipeline"
	context: {name: "logs", appName: "payments", namespace: "payments"}
}

// Every object the pipeline writes carries its own label, and every selector reads it.
_mine: matchLabels: "fluent-bit.addons.oam.dev/pipeline-name": "logs"

"a FluentBitConfig the agents read, selecting only the pipeline's own objects": test.#ComponentRender & _pipeline & {
	parameter: {}
	expect: {
		output: {
			apiVersion: "fluentbit.fluent.io/v1alpha2"
			kind:       "FluentBitConfig"
			metadata: {
				name: "logs"
				labels: {"fluent-bit.addons.oam.dev/pipeline": "true", "fluent-bit.addons.oam.dev/pipeline-name": "logs"}
			}
			spec: {
				filterSelector:                 _mine
				outputSelector:                 _mine
				parserSelector:                 _mine
				clusterParserSelector:          _mine
				multilineParserSelector:        _mine
				clusterMultilineParserSelector: _mine
			} @exact()
		}
		outputs: {} @exact()
	}
}

"an opensearch sink with its credentials from a Secret in the namespace": test.#ComponentRender & _pipeline & {
	parameter: sinks: [{
		name:  "opensearch"
		type:  "opensearch"
		host:  "search.payments.internal"
		index: "payments"
		tls:   true
		credentials: {secret: "payments-opensearch", keys: {httpUser: "username", httpPassword: "password"}}
	}]
	expect: outputs: "sink-opensearch": {
		apiVersion: "fluentbit.fluent.io/v1alpha2"
		kind:       "Output"
		metadata: {name: "logs-opensearch", labels: "fluent-bit.addons.oam.dev/pipeline-name": "logs"}
		spec: {
			match: "kube.*"
			opensearch: {
				host: "search.payments.internal"
				port: 9200
				tls: verify: true
				index:            "payments"
				suppressTypeName: true
				replaceDots:      true
				httpUser: valueFrom: secretKeyRef: {name: "payments-opensearch", key: "username"}
				httpPassword: valueFrom: secretKeyRef: {name: "payments-opensearch", key: "password"}
			} @exact()
		} @exact()
	}
}

"each sink type, as the admission policy admits it": test.#ComponentRender & _pipeline & {
	parameter: sinks: [
		{name: "lk", type: "loki", host: "loki.payments.svc", path: "/loki/api/v1/push", credentials: {secret: "s", keys: {bearerToken: "t", tenantID: "id"}}},
		{name: "otel", type: "opentelemetry", host: "otel", headers: "X-Scope": "payments", credentials: {secret: "s", keys: httpPassword: "p"}},
		{name: "es", type: "elasticsearch", host: "es"},
		{name: "web", type: "http", host: "collector", port: 8080},
		{name: "spl", type: "splunk", host: "splunk", index: "payments", credentials: {secret: "s", keys: splunkToken: "hec"}},
		{name: "dd", type: "datadog", service: "payments", tags: "team:payments", credentials: {secret: "s", keys: apiKey: "k"}},
		{name: "fwd", type: "forward", host: "fluentd", credentials: {secret: "s", keys: {username: "u", password: "p"}}},
	]
	expect: outputs: {
		"sink-lk": spec: {
			loki: {
				host: "loki.payments.svc"
				port: 3100
				uri:  "/loki/api/v1/push"
				labels: [
					"namespace=$kubernetes['namespace_name']",
					"app=$kubernetes['labels']['app.oam.dev/name']",
					"component=$kubernetes['labels']['app.oam.dev/component']",
				]
				lineFormat: "json"
				bearerToken: valueFrom: secretKeyRef: {name: "s", key: "t"}
				tenantID: valueFrom: secretKeyRef: {name: "s", key: "id"}
			} @exact()
		}
		"sink-otel": spec: {
			opentelemetry: {
				host:    "otel"
				port:    4318
				logsUri: "/v1/logs"
				header: "X-Scope": "payments"
				httpPassword: valueFrom: secretKeyRef: {name: "s", key: "p"}
			} @exact()
		}
		"sink-es": spec: {
			es: {host: "es", port: 9200, index: "fluent-bit", suppressTypeName: "On", replaceDots: true} @exact()
		}
		"sink-web": spec: {
			http: {host: "collector", port: 8080, uri: "/", format: "json_lines"} @exact()
		}
		"sink-spl": spec: {
			splunk: {
				host:       "splunk"
				port:       8088
				eventIndex: "payments"
				splunkToken: valueFrom: secretKeyRef: {name: "s", key: "hec"}
			} @exact()
		}
		"sink-dd": spec: {
			datadog: {
				host:       "http-intake.logs.datadoghq.com"
				tls:        true
				compress:   "gzip"
				dd_service: "payments"
				dd_source:  "kubernetes"
				dd_tags:    "team:payments"
				apikey: valueFrom: secretKeyRef: {name: "s", key: "k"}
			} @exact()
		}
		"sink-fwd": spec: {
			forward: {
				host: "fluentd"
				port: 24224
				username: valueFrom: secretKeyRef: {name: "s", key: "u"}
				password: valueFrom: secretKeyRef: {name: "s", key: "p"}
			} @exact()
		}
	}
}

"drop and throttle, as one Filter: levels, then paths, then the rate": test.#ComponentRender & _pipeline & {
	parameter: {
		drop: {levels: ["DEBUG", "trace"], paths: ["/healthz", "/static/app.js"]}
		throttle: rate: 1000
	}
	expect: outputs: filter: {
		apiVersion: "fluentbit.fluent.io/v1alpha2"
		kind:       "Filter"
		metadata: {name: "logs", labels: "fluent-bit.addons.oam.dev/pipeline-name": "logs"}
		spec: {
			match: "kube.*"
			filters: [
				{grep: exclude: "level ^(?i:debug|trace)$"},
				{grep: exclude: #"log (?:/healthz|/static/app\.js)"#},
				{throttle: {rate: 1000, window: 5, interval: "1s", printStatus: true}},
			] @exact()
		} @exact()
	}
}

"never sets matchRegex, which the agents would read past the namespace": test.#ComponentRender & _pipeline & {
	parameter: {sinks: [{name: "lk", type: "loki", host: "loki"}], drop: levels: ["debug"]}
	expect: outputs: {
		"sink-lk": spec: matchRegex?: _|_
		filter: spec: matchRegex?:    _|_
	}
}

"refuses two sinks of one name": test.#ComponentRender & _pipeline & {
	parameter: sinks: [{name: "a", type: "loki", host: "a"}, {name: "a", type: "loki", host: "b"}]
	expect: error: =~"sinks names a more than once"
}

"refuses a sink with no host": test.#ComponentRender & _pipeline & {
	parameter: sinks: [{name: "a", type: "loki"}]
	expect: error: =~"sink a needs a host"
}

"refuses a credential header, saying why": test.#ComponentRender & _pipeline & {
	parameter: sinks: [{name: "otel", type: "opentelemetry", host: "o", headers: "X-Api-Key": "abc"}]
	expect: error: =~"sink otel: headers X-Api-Key is a credential, which can't come from a Secret in a header"
}

"refuses an environment variable in a header": test.#ComponentRender & _pipeline & {
	parameter: sinks: [{name: "otel", type: "opentelemetry", host: "o", headers: "X-Scope": "${HOSTNAME}"}]
	expect: error: =~"headers"
}

"refuses a credential the type doesn't take": test.#ComponentRender & _pipeline & {
	parameter: sinks: [{name: "dd", type: "datadog", credentials: {secret: "s", keys: httpUser: "u"}}]
	expect: error: =~"sink dd: a datadog sink takes credentials apiKey, not httpUser"
}

"refuses an s3 sink, which writes as the agents' own identity": test.#ComponentRender & _pipeline & {
	parameter: sinks: [{name: "arch", type: "s3"}]
	expect: error: =~"type"
}

"refuses a path a grep couldn't hold": test.#ComponentRender & _pipeline & {
	parameter: drop: paths: ["/a|b"]
	expect: error: =~"paths"
}

"healthy once applied, naming the sinks and where to look": test.#ComponentStatus & _pipeline & {
	parameter: sinks: [{name: "opensearch", type: "opensearch", host: "o"}, {name: "lk", type: "loki", host: "l"}]
	observed: output: {}
	expect: {
		healthy: true
		message: "Sending the namespace's logs to opensearch, lk. The Fluent Operator reports nothing back: kubectl -n fluent logs deploy/fluent-operator names a sink it skipped, such as one whose Secret is missing"
		details: sinks: "opensearch, lk"
	}
}

"with no sinks, says the logs go to the platform's outputs only": test.#ComponentStatus & _pipeline & {
	parameter: drop: levels: ["debug"]
	observed: output: {}
	expect: message: =~"^Sending the namespace's logs to the platform's outputs only"
}
