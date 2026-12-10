import "vela/kube"

connection: {
	type:        "source"
	alias:       "ClickHouse Connection"
	description: "How to reach a ClickHouse cluster another Application made: its host, HTTP and native ports, version and whether it is ready, for components to point their clients at. Reads no passwords: those stay in the Secrets they came from."
}

template: {
	schema: {
		name:      string
		namespace: string
		host:      string
		http:      int
		native:    int
		version:   string
		ready:     bool
	}

	// A cluster's address changes only when it is made again; a failed read keeps serving the last good one.
	storage: {
		storageTTL:     "5m"
		onStaleFailure: "use-stale"
	}

	parameter: {
		// +usage=The cluster's name: the cluster component that made it
		// +ui:label=Cluster
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The cluster's namespace. Default: the Application's. Under authentication, the Application's user must be able to read ClickHouseClusters there
		// +ui:label=Namespace
		namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}

	_ns: *parameter.namespace | context.namespace
	_cluster: kube.#Get & {
		$params: resource: {
			apiVersion: "clickhouse.com/v1alpha1"
			kind:       "ClickHouseCluster"
			metadata: {name: parameter.name, namespace: _ns}
		}
	}
	_s: *_cluster.$returns.status | {}

	output: {
		name:      parameter.name
		namespace: _ns
		// The operator's headless Service, the address the cluster component reports.
		host:    "\(parameter.name)-clickhouse-headless.\(_ns)"
		http:    8123
		native:  9000
		version: *_s.version | ""
		ready: len([for c in *_s.conditions | [] if c.type == "Ready" if c.status == "True" {c}]) > 0
	}
}
