import ( "vela/test"

	// The docs' examples, word for word.
)

"docs: the platform outputs": test.#AddonRender & {
	addon: ".."
	parameter: outputs: [{
		name: "loki"
		type: "loki"
		host: "loki.o11y-system.svc"
	}, {
		name:  "search"
		type:  "opensearch"
		host:  "opensearch.logging.svc"
		index: "platform"
		tls:   true
		credentials: keys: {httpUser: "opensearch-user", httpPassword: "opensearch-password"}
	}, {
		name: "alerts"
		type: "datadog"
		namespaces: ["payments", "shop"]
		credentials: keys: apiKey: "datadog-api-key"
	}]
	expect: {
		components: {
			"fluent-bit-platform": properties: {
				objects: [_, _, {metadata: name: "fluent-bit-loki"}] @exact()
			}
			"fluent-bit-outputs": properties: {
				objects: [{
					metadata: name: "fluent-bit-search"
					spec: opensearch: {
						host:  "opensearch.logging.svc"
						index: "platform"
						tls: verify: true
						httpUser: valueFrom: secretKeyRef: {name: "fluent-bit-output-credentials", key: "opensearch-user"}
					}
				}, {
					metadata: name: "fluent-bit-alerts"
					spec: {
						matchRegex: #"^(?:[0-9a-f]{32}\.)?kube\.var\.log\.containers\.[^_]+_(?:payments|shop)_"#
						datadog: apikey: valueFrom: secretKeyRef: {name: "fluent-bit-output-credentials", key: "datadog-api-key"}
					}
				}] @exact()
			}
		}
		application: spec: workflow: steps: [_, _, _, {
			name: "fluent-bit-credentials"
			properties: keys: ["datadog-api-key", "opensearch-password", "opensearch-user"]
		}, ...]
	}
}

"docs: the logs trait on the payments api": test.#TraitRender & {
	definition: "fluent-bit/v1alpha1/logs"
	context: {name: "api", appName: "payments", namespace: "payments"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "api", spec: template: spec: containers: [{name: "api", image: "ghcr.io/acme/payments-api:1.4.2"}]}
	parameter: {
		parser: "json"
		drop: {
			levels: ["debug"]
			paths: ["/healthz", "/readyz"]
		}
	}
	expect: output: spec: template: metadata: {
		annotations: {
			"fluentbit.io/parser":                   "json"
			"fluent-bit.addons.oam.dev/drop-levels": "debug"
			"fluent-bit.addons.oam.dev/drop-paths":  "/healthz,/readyz"
		} @exact()
	}
}

_docsPipeline: {
	definition: "fluent-bit/v1alpha1/pipeline"
	context: {name: "logs", appName: "payments-logs", namespace: "payments"}
}

"docs: a pipeline of payments' own": test.#ComponentRender & _docsPipeline & {
	parameter: sinks: [{
		name:  "opensearch"
		type:  "opensearch"
		host:  "search.payments.internal"
		index: "payments"
		tls:   true
		credentials: {
			secret: "payments-opensearch"
			keys: {httpUser: "username", httpPassword: "password"}
		}
	}]
	expect: outputs: "sink-opensearch": spec: opensearch: {
		host:  "search.payments.internal"
		index: "payments"
		tls: verify: true
		httpUser: valueFrom: secretKeyRef: {name: "payments-opensearch", key: "username"}
		httpPassword: valueFrom: secretKeyRef: {name: "payments-opensearch", key: "password"}
	}
}

"docs: dropping and throttling a namespace": test.#ComponentRender & _docsPipeline & {
	parameter: {
		drop: {
			levels: ["debug", "trace"]
			paths: ["/healthz"]
		}
		throttle: rate: 1000
	}
	expect: outputs: {
		filter: spec: {
			filters: [
				{grep: exclude: "level ^(?i:debug|trace)$"},
				{grep: exclude: "log (?:/healthz)"},
				{throttle: {rate: 1000, window: 5, interval: "1s"}},
			] @exact()
		}
		"sink-opensearch"?: _|_
	}
}
