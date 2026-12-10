import "vela/kube"

connection: {
	type:        "source"
	alias:       "SeaweedFS Connection"
	description: "How to reach a SeaweedFS store another Application made, such as a platform's shared one: its S3 and filer endpoints, its version and whether it is ready, for components to point their S3 clients at. Reads no keys: a bucket's key stays in its Secret."
}

template: {
	schema: {
		name:      string
		namespace: string
		s3:        string
		filer:     string
		version:   string
		ready:     bool
	}

	// A store's endpoints change only when it is made again; a failed read keeps serving the last good ones.
	storage: {
		storageTTL:     "5m"
		onStaleFailure: "use-stale"
	}

	parameter: {
		// +usage=The store's name: the cluster component that made it
		// +ui:label=Store
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The store's namespace. Default: the Application's. Under authentication, the Application's user must be able to read Seaweeds there
		// +ui:label=Namespace
		namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}

	_ns: *parameter.namespace | context.namespace
	_store: kube.#Get & {
		$params: resource: {
			apiVersion: "seaweed.seaweedfs.com/v1"
			kind:       "Seaweed"
			metadata: {name: parameter.name, namespace: _ns}
		}
	}
	_s: *_store.$returns.status | {}

	output: {
		name:      parameter.name
		namespace: _ns
		// The operator's Service names, which it also reports once the parts are up.
		s3:      *_s.s3.endpoint | "http://\(parameter.name)-s3.\(_ns).svc:8333"
		filer:   *_s.filer.endpoint | "http://\(parameter.name)-filer.\(_ns).svc:8888"
		version: *_store.$returns.spec.version | ""
		ready:   len([for c in *_s.conditions | [] if c.type == "Ready" if c.status == "True" {c}]) > 0
	}
}
