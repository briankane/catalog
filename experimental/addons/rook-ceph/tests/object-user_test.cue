import "vela/test"

_u: {
	definition: "rook-ceph/v1alpha1/object-user"
	context: {name: "loki", appName: "storage", namespace: "vela-system", appNamespace: "vela-system"}
	parameter: store: "objects"
}

"renders a user of the store in rook-ceph, with no key of its own": test.#ComponentRender & _u & {
	expect: output: {
		apiVersion: "ceph.rook.io/v1"
		kind:       "CephObjectStoreUser"
		metadata: {name: "loki", namespace: "rook-ceph"}
		spec: {store: "objects", displayName: "loki"} @exact()
	}
}

"maps capabilities and quotas": test.#ComponentRender & _u & {
	parameter: {displayName: "Loki", capabilities: bucket: "read", quotas: {maxBuckets: 10, maxSize: "100G"}}
	expect: output: {
		spec: {
			store:       "objects"
			displayName: "Loki"
			capabilities: {bucket: "read"} @exact()
			quotas: {maxBuckets: 10, maxSize: "100G"} @exact()
			keys?: _|_
		} @exact()
	}
}

"ready, naming the Secret Rook keeps its keys in": test.#ComponentStatus & _u & {
	observed: output: status: phase: "Ready"
	expect: {
		healthy: true
		message: "Ready: keys in Secret rook-ceph/rook-ceph-object-user-objects-loki"
		details: {secret: "rook-ceph-object-user-objects-loki", namespace: "rook-ceph"} @exact()
	}
}

"waiting for Rook": test.#ComponentStatus & _u & {
	observed: output: {}
	expect: {healthy: false, message: "Pending: waiting for Rook to make the user in store objects"}
}
