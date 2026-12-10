import "vela/test"

_connection: {
	definition: "seaweedfs/v1alpha1/connection"
	context: {name: "reports", namespace: "team-a"}
	crds: ["crds/seaweeds.yaml"]
}

_store: {
	_name: string
	_ns:   string
	apiVersion: "seaweed.seaweedfs.com/v1"
	kind:       "Seaweed"
	metadata: {name: _name, namespace: _ns}
	spec: {image: "chrislusf/seaweedfs", version: "4.57"}
	status: {
		conditions: [{type: "Ready", status: "True", reason: "Ready", lastTransitionTime: "2026-12-10T00:00:00Z", message: ""}]
		s3: endpoint:    "http://\(_name)-s3.\(_ns).svc:8333"
		filer: endpoint: "http://\(_name)-filer.\(_ns).svc:8888"
	}
}

_shared: _store & {_name: "shared", _ns: "storage"}

"a store in another namespace: its endpoints, version and readiness": test.#SourceExec & _connection & {
	parameter: {name: "shared", namespace: "storage"}
	resources: [_shared]
	expect: {
		output: {
			name:      "shared"
			namespace: "storage"
			s3:        "http://shared-s3.storage.svc:8333"
			filer:     "http://shared-filer.storage.svc:8888"
			version:   "4.57"
			ready:     true
		} @exact()
		calls: "vela/kube": "#Get": [{$params: resource: {kind: "Seaweed", metadata: {name: "shared", namespace: "storage"}}}]
	}
}

"a store in the Application's namespace by default": test.#SourceExec & _connection & {
	parameter: name: "files"
	resources: [_store & {_name: "files", _ns: "team-a"}]
	expect: output: {namespace: "team-a", s3: "http://files-s3.team-a.svc:8333"}
}

"a store still starting: not ready, its Service addresses already known": test.#SourceExec & _connection & {
	parameter: {name: "shared", namespace: "storage"}
	resources: [{
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "Seaweed"
		metadata: {name: "shared", namespace: "storage"}
		spec: {image: "chrislusf/seaweedfs", version: "4.57"}
	}]
	expect: output: {
		s3:    "http://shared-s3.storage.svc:8333"
		filer: "http://shared-filer.storage.svc:8888"
		ready: false
	}
}

"a store that isn't there is an error": test.#SourceExec & _connection & {
	parameter: {name: "nope", namespace: "storage"}
	resources: []
	expect: error: =~"nope"
}
