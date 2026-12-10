import "vela/test"

_agg: {
	definition: "../crates/vector/v1alpha1/definitions/aggregator"
	context: {name: "logs", appName: "payments", namespace: "team-payments"}
}

_grafana: {name: "team-loki", type: "loki", endpoint: "https://logs-prod-eu.grafana.net", credentials: secret: "grafana-cloud"}

"runs a Vector aggregator fed by the node agents, with its own sinks": test.#ComponentRender & _agg & {
	parameter: sinks: [_grafana]
	expect: {
		output: {
			apiVersion: "apps/v1"
			kind:       "Deployment"
			metadata: name: "logs"
			spec: {
				replicas: 1
				selector: matchLabels: "app.oam.dev/component": "logs"
				template: {
					// The agents never collect the aggregator's own logs, so nothing it prints loops back.
					metadata: labels: {"app.oam.dev/component": "logs", "app.kubernetes.io/name": "vector-aggregator", "vector.dev/collect": "false"}
					spec: containers: [{
						name:  "vector"
						image: "timberio/vector:0.63.0-distroless-libc"
						args: ["--config", "/etc/vector/vector.yaml"]
						// Vector reads its sinks' credentials from files: it leaves ${VAR} in a config unexpanded.
						env?: _|_
						volumeMounts: [_, _, {name: "sink-credentials", mountPath: "/etc/vector-credentials", readOnly: true}]
					}]
					spec: volumes: [_, _, {name: "sink-credentials", projected: sources: [{secret: {name: "grafana-cloud", items: [
						{key: "username", path: "VECTOR_SINK_TEAM_LOKI_USER"},
						{key: "password", path: "VECTOR_SINK_TEAM_LOKI_PASSWORD"},
					]}}]}]
				}
			}
		}
		outputs: {
			service: {kind: "Service", metadata: name: "logs", spec: ports: [{name: "vector", port: 6000}]}
			// The marker the agents' gate routes this namespace's logs by.
			marker: {
				kind: "ConfigMap"
				metadata: {name: "vector-aggregator-logs", labels: "vector.addons.oam.dev/kind": "aggregator"}
				data: service: "logs"
			}
			"network-policy": {
				kind: "NetworkPolicy"
				spec: {
					podSelector: matchLabels: "app.oam.dev/component": "logs"
					ingress: [{
						from: [{namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "vector", podSelector: matchLabels: "app.kubernetes.io/name": "vector"}]
						ports: [{port: 6000}]
					}]
				}
			}
		}
	}
}

"writes a config of the agents' feed, deduped, through the team's steps, to each sink": test.#ComponentRender & _agg & {
	parameter: {
		parse: format: "json"
		keepOnly:  ".level != \"debug\""
		transform: "del(.card_number)"
		sinks: [_grafana]
	}
	expect: outputs: config: {
		kind: "ConfigMap"
		metadata: name: "logs-vector"
		data: "vector.yaml": """
			secret:
			  credentials:
			    type: directory
			    path: /etc/vector-credentials
			data_dir: /vector-data-dir
			sources:
			  vector_in:
			    type: vector
			    address: "0.0.0.0:6000"
			transforms:
			  vector_dedupe:
			    type: dedupe
			    inputs:
			      - vector_in
			    fields:
			      match:
			        - kubernetes.pod_uid
			        - kubernetes.container_name
			        - timestamp
			        - message
			    cache:
			      num_events: 20000
			  vector_steps:
			    type: remap
			    inputs:
			      - vector_dedupe
			    drop_on_abort: true
			    source: |-
			      . = merge(., object!(parse_json!(string!(.message))))
			      if !(.level != "debug") { abort }
			      del(.card_number)
			sinks:
			  team-loki:
			    type: loki
			    inputs:
			      - vector_steps
			    endpoint: https://logs-prod-eu.grafana.net
			    encoding:
			      codec: json
			    labels:
			      namespace: '{{ kubernetes.pod_namespace }}'
			      app: '{{ kubernetes.pod_labels."app.oam.dev/name" }}'
			    auth:
			      strategy: basic
			      user: SECRET[credentials.VECTOR_SINK_TEAM_LOKI_USER]
			      password: SECRET[credentials.VECTOR_SINK_TEAM_LOKI_PASSWORD]

			"""
	}
}

"sends to a platform sink through the relay, stamped with the sink's name": test.#ComponentRender & _agg & {
	parameter: sinks: [{name: "to-platform", type: "platform", platformSinks: ["platform-loki"]}]
	expect: outputs: config: data: "vector.yaml": =~"""
		  to-platform:
		    type: vector
		    inputs:
		      - vector_platform_to-platform
		    address: http://vector-relay.vector.svc:6000
		"""
}

"stamps what goes to the relay with the platform sinks it names and its namespace": test.#ComponentRender & _agg & {
	parameter: sinks: [{name: "to-platform", type: "platform", platformSinks: ["platform-loki", "archive"]}]
	expect: outputs: config: data: "vector.yaml": =~"""
		  vector_platform_to-platform:
		    type: remap
		    inputs:
		      - vector_dedupe
		    source: |-
		      .vector_platform_sinks = \\["platform-loki","archive"\\]
		      .vector_namespace = "team-payments"
		"""
}

"a sink keeps only the events it says": test.#ComponentRender & _agg & {
	parameter: sinks: [_grafana & {only: ".level == \"error\""}]
	expect: outputs: config: data: "vector.yaml": =~"vector_only_team-loki:\n    type: filter\n    inputs:\n      - vector_dedupe\n    condition: .level == \"error\"\nsinks:\n  team-loki:\n    type: loki\n    inputs:\n      - vector_only_team-loki\n"
}

"takes pushed events over HTTP from the namespace's own pods": test.#ComponentRender & _agg & {
	parameter: {sinks: [_grafana], receive: http: true}
	expect: outputs: {
		service: spec: ports: [{port: 6000}, {name: "http", port: 8080}]
		"network-policy": spec: ingress: [_, {from: [{podSelector: {}}], ports: [{port: 8080}]}]
		// Pushed events skip dedupe: they carry no pod to tell repeats apart by.
		config: data: "vector.yaml": =~"vector_push:\n    type: http_server\n    address: \"0.0.0.0:8080\"(.|\n)*team-loki:\n    type: loki\n    inputs:\n      - vector_dedupe\n      - vector_push\n"
	}
}

"keeps a larger dedupe cache for a busy namespace": test.#ComponentRender & _agg & {
	parameter: {sinks: [_grafana], dedupeCache: 100000}
	expect: outputs: config: data: "vector.yaml": =~"num_events: 100000"
}

"refuses a sink name the config uses itself": test.#ComponentRender & _agg & {
	parameter: sinks: [{name: "vector_in", type: "console"}]
	expect: error: =~"vector_ is kept for the aggregator's own steps"
}

"refuses a sink name twice": test.#ComponentRender & _agg & {
	parameter: sinks: [_grafana, _grafana]
	expect: error: =~"sinks names team-loki more than once"
}

"refuses a platform sink naming none of the platform's": test.#ComponentRender & _agg & {
	parameter: sinks: [{name: "to-platform", type: "platform", platformSinks: []}]
	expect: error: =~"platformSinks"
}

"healthy once its pods are ready, naming the sinks": test.#ComponentStatus & _agg & {
	parameter: sinks: [_grafana]
	observed: output: status: {replicas: 1, readyReplicas: 1, updatedReplicas: 1, observedGeneration: 1}
	expect: {healthy: true, message: "1/1 ready. Sinks: team-loki", details: sinks: "team-loki"}
}

"not healthy while Vector refuses its config, saying where to look": test.#ComponentStatus & _agg & {
	parameter: sinks: [_grafana]
	observed: output: {
		metadata: namespace: "team-payments"
		status: {replicas: 1, readyReplicas: 0, updatedReplicas: 1, observedGeneration: 1}
	}
	expect: {healthy: false, message: "0/1 ready. If Vector refused its config: kubectl -n team-payments logs deploy/logs"}
}

"joins a stack trace into one event before the steps, per container": test.#ComponentRender & _agg & {
	parameter: {multilineStart: "^\\S", parse: format: "json", sinks: [_grafana]}
	expect: outputs: config: data: "vector.yaml": =~"""
		  vector_multiline:
		    type: reduce
		    inputs:
		      - vector_dedupe
		    group_by:
		      - kubernetes.pod_uid
		      - kubernetes.container_name
		    starts_when: match\\(string\\(.message\\) \\?\\? "", r'\\^\\\\S'\\)
		    merge_strategies:
		      message: concat_newline
		    expire_after_ms: 2000
		  vector_steps:
		    type: remap
		    inputs:
		      - vector_multiline
		"""
}

"sends joined events straight to the sinks when there are no steps": test.#ComponentRender & _agg & {
	parameter: {multilineStart: "^\\S", sinks: [_grafana]}
	expect: outputs: config: data: "vector.yaml": =~"team-loki:\n    type: loki\n    inputs:\n      - vector_multiline\n"
}

"refuses a multilineStart with a quote": test.#ComponentRender & _agg & {
	parameter: {multilineStart: "a'b", sinks: [_grafana]}
	expect: error: =~"multilineStart"
}

"takes OpenTelemetry logs pushed by the namespace's own pods, over gRPC and HTTP": test.#ComponentRender & _agg & {
	parameter: {sinks: [_grafana], receive: otlp: true}
	expect: outputs: {
		service: spec: ports: [{port: 6000}, {name: "otlp-grpc", port: 4317}, {name: "otlp-http", port: 4318}]
		"network-policy": spec: ingress: [_, {from: [{podSelector: {}}], ports: [{port: 4317}, {port: 4318}]}]
		// The source's logs output alone: its metrics and traces go nowhere.
		config: data: "vector.yaml": =~"vector_otlp:\n    type: opentelemetry\n    grpc:\n      address: \"0.0.0.0:4317\"\n    http:\n      address: \"0.0.0.0:4318\"(.|\n)*vector_otlp_unread:\n    type: blackhole\n    inputs:\n      - vector_otlp.metrics\n      - vector_otlp.traces\n(.|\n)*team-loki:\n    type: loki\n    inputs:\n      - vector_dedupe\n      - vector_otlp.logs\n"
	}
}

"takes HTTP and OpenTelemetry pushes together, through the team's steps": test.#ComponentRender & _agg & {
	parameter: {sinks: [_grafana], receive: {http: true, otlp: true}, transform: ".team = \"pay\""}
	expect: outputs: config: data: "vector.yaml": =~"vector_steps:\n    type: remap\n    inputs:\n      - vector_dedupe\n      - vector_push\n      - vector_otlp.logs\n"
}

"sends a team's logs to its own OpenTelemetry collector, as OTLP records of its namespace": test.#ComponentRender & _agg & {
	parameter: sinks: [{name: "team-otel", type: "opentelemetry", endpoint: "http://otel.team-payments:4318", credentials: secret: "otel-key"}]
	expect: outputs: config: data: "vector.yaml": =~"""
		  vector_otel_team-otel:
		    type: remap
		    inputs:
		      - vector_dedupe
		    source: |-
		      .vector_namespace = "team-payments"
		"""
	expect: outputs: config: data: "vector.yaml": =~"""
		  team-otel:
		    type: opentelemetry
		    inputs:
		      - vector_otel_team-otel
		    protocol:
		      type: http
		      uri: http://otel.team-payments:4318/v1/logs
		      method: post
		      encoding:
		        codec: otlp
		      request:
		        headers:
		          authorization: SECRET\\[credentials.VECTOR_SINK_TEAM_OTEL_API_KEY\\]
		"""
	expect: output: spec: template: spec: volumes: [_, _, {name: "sink-credentials", projected: sources: [{secret: {name: "otel-key", items: [{key: "api-key", path: "VECTOR_SINK_TEAM_OTEL_API_KEY"}]}}]}]
}

"writes a team's logs to its own ClickHouse, in the OpenTelemetry logs table's columns": test.#ComponentRender & _agg & {
	parameter: sinks: [{name: "team-ch", type: "clickhouse", endpoint: "http://clickhouse.team-payments:8123", table: "logs", credentials: secret: "ch"}]
	expect: outputs: config: data: "vector.yaml": =~"""
		  team-ch:
		    type: clickhouse
		    inputs:
		      - vector_ch_team-ch
		    endpoint: http://clickhouse.team-payments:8123
		    database: default
		    table: logs
		    skip_unknown_fields: true
		    date_time_best_effort: true
		    auth:
		      strategy: basic
		      user: SECRET\\[credentials.VECTOR_SINK_TEAM_CH_USER\\]
		      password: SECRET\\[credentials.VECTOR_SINK_TEAM_CH_PASSWORD\\]
		"""
	expect: outputs: config: data: "vector.yaml": =~"\"ResourceAttributes\": res"
}

"writes a team's logs to an S3-compatible store at its own endpoint, with the key names its Secret uses": test.#ComponentRender & _agg & {
	parameter: sinks: [{name: "archive", type: "s3", bucket: "media-logs", endpoint: "http://shared-s3.storage.svc:8333", credentials: {secret: "media-logs-s3", "access-key-id": "accessKey", "secret-access-key": "secretKey"}}]
	expect: outputs: config: data: "vector.yaml": =~"  archive:\n    type: aws_s3\n    inputs:\n      - vector_dedupe\n    bucket: media-logs\n    key_prefix: date=%F/\n    region: us-east-1\n    encoding:\n      codec: json\n    endpoint: http://shared-s3.storage.svc:8333\n    force_path_style: true\n    auth:\n      access_key_id: SECRET\\[credentials.VECTOR_SINK_ARCHIVE_ACCESS_KEY_ID\\]\n"
}

"sends a team's logs to Datadog at an endpoint of its own": test.#ComponentRender & _agg & {
	parameter: sinks: [{name: "ours", type: "datadog_logs", endpoint: "http://payments-intake.team-payments:8080", credentials: secret: "payments-datadog"}]
	expect: outputs: config: data: "vector.yaml": =~"  ours:\n    type: datadog_logs\n    inputs:\n      - vector_dedupe\n    default_api_key: SECRET\\[credentials.VECTOR_SINK_OURS_API_KEY\\]\n    endpoint: http://payments-intake.team-payments:8080\n"
}

"reads an S3 key from the key names its Secret uses": test.#ComponentRender & _agg & {
	parameter: sinks: [{name: "archive", type: "s3", bucket: "media-logs", endpoint: "http://shared-s3.storage.svc:8333", credentials: {secret: "media-logs-s3", "access-key-id": "accessKey", "secret-access-key": "secretKey"}}]
	expect: output: spec: template: spec: volumes: [_, _, {name: "sink-credentials", projected: sources: [{secret: {name: "media-logs-s3", items: [{key: "accessKey", path: "VECTOR_SINK_ARCHIVE_ACCESS_KEY_ID"}, {key: "secretKey", path: "VECTOR_SINK_ARCHIVE_SECRET_ACCESS_KEY"}]}}]}, ...]
}

"refuses an S3 sink with neither a region nor an endpoint": test.#ComponentRender & _agg & {
	parameter: sinks: [{name: "archive", type: "s3", bucket: "media-logs"}]
	expect: error: =~"sink archive needs a bucket, and a region or an endpoint"
}

"keeps each day's archive in a folder of its own": test.#ComponentRender & _agg & {
	parameter: sinks: [{name: "archive", type: "s3", bucket: "media-logs", region: "eu-west-1"}]
	expect: outputs: config: data: "vector.yaml": =~"\n    key_prefix: date=%F/\n"
}
