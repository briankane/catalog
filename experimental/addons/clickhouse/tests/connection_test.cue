import "vela/test"

_connection: {
	definition: "clickhouse/v1alpha1/connection"
	context: {name: "dashboards", namespace: "team-a"}
	crds: ["crds/clickhouseclusters.yaml"]
}

_cluster: {
	_name: string
	_ns:   string
	apiVersion: "clickhouse.com/v1alpha1"
	kind:       "ClickHouseCluster"
	metadata: {name: _name, namespace: _ns}
	spec: replicas: 1
	status: {
		version: "26.11.15.10"
		conditions: [{type: "Ready", status: "True", reason: "Ready", lastTransitionTime: "2026-12-10T00:00:00Z", message: ""}]
	}
}

"a cluster in another namespace: its host, ports, version and readiness": test.#SourceExec & _connection & {
	parameter: {name: "events", namespace: "observability"}
	resources: [_cluster & {_name: "events", _ns: "observability"}]
	expect: {
		output: {
			name:      "events"
			namespace: "observability"
			host:      "events-clickhouse-headless.observability"
			http:      8123
			native:    9000
			version:   "26.11.15.10"
			ready:     true
		} @exact()
		calls: "vela/kube": "#Get": [{$params: resource: {kind: "ClickHouseCluster", metadata: {name: "events", namespace: "observability"}}}]
	}
}

"a cluster in the Application's namespace by default": test.#SourceExec & _connection & {
	parameter: name: "events"
	resources: [_cluster & {_name: "events", _ns: "team-a"}]
	expect: output: {namespace: "team-a", host: "events-clickhouse-headless.team-a"}
}

"a cluster still starting: not ready, its address already known": test.#SourceExec & _connection & {
	parameter: {name: "events", namespace: "observability"}
	resources: [{
		apiVersion: "clickhouse.com/v1alpha1"
		kind:       "ClickHouseCluster"
		metadata: {name: "events", namespace: "observability"}
		spec: replicas: 1
	}]
	expect: output: {host: "events-clickhouse-headless.observability", version: "", ready: false}
}

"a cluster that isn't there is an error": test.#SourceExec & _connection & {
	parameter: {name: "nope", namespace: "observability"}
	resources: []
	expect: error: =~"nope"
}
