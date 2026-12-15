import "vela/test"

_obj: {
	definition: "nats/v1alpha1/object-store"
	context: {name: "assets", namespace: "shop", appName: "shop"}
}

"an object store named for the component, on file storage, kept when the Application goes": test.#ComponentRender & _obj & {
	parameter: {}
	expect: output: {
		apiVersion: "jetstream.nats.io/v1beta2"
		kind:       "ObjectStore"
		metadata: {name: "assets", namespace: "shop"}
		spec: {
			bucket:        "assets"
			storage:       "file"
			replicas:      1
			preventDelete: true
		} @exact()
	}
}

"its limits and account": test.#ComponentRender & _obj & {
	parameter: {
		bucket:      "shop_assets"
		description: "Product images"
		ttl:         "720h"
		maxBytes:    "20Gi"
		storage:     "file"
		replicas:    3
		compression: true
		account:     "shop-nats"
		keep:        false
	}
	expect: output: spec: {
		bucket:        "shop_assets"
		description:   "Product images"
		ttl:           "720h"
		maxBytes:      21474836480
		storage:       "file"
		replicas:      3
		compression:   true
		account:       "shop-nats"
		preventDelete: false
	} @exact()
}

"refuses a bucket name NATS can't use": test.#ComponentRender & _obj & {
	parameter: bucket: "shop assets"
	expect: error: =~"shop assets"
}

"refuses two replicas": test.#ComponentRender & _obj & {
	parameter: replicas: 2
	expect: error: =~"replicas"
}

_observed: {
	_gen:    *1 | int
	_status: *"True" | string
	_reason: *"Ready" | string
	_msg:    *"ObjectStore successfully created or updated." | string
	output: {
		metadata: generation: _gen
		spec: {bucket: "assets", storage: "file", replicas: *3 | int}
		status: {
			observedGeneration: 1
			conditions: [{type: "Ready", status: _status, reason: _reason, message: _msg, lastTransitionTime: "2026-12-15T10:00:00Z"}]
		}
	}
}

"healthy once NACK has made it": test.#ComponentStatus & _obj & {
	parameter: replicas: 3
	observed: _observed
	expect: {
		healthy: true
		message: "Object store assets, file, 3 replicas"
		details: {bucket: "assets", account: ""}
	}
}

"unhealthy with NATS's error": test.#ComponentStatus & _obj & {
	parameter: {}
	observed: _observed & {_status: "False", _reason: "Errored", _msg: "create or update object store: nats: insufficient resources"}
	expect: {healthy: false, message: "create or update object store: nats: insufficient resources"}
}

"unhealthy while Ready is for an older generation": test.#ComponentStatus & _obj & {
	parameter: {}
	observed: _observed & {_gen: 2}
	expect: {healthy: false, message: "Waiting for NACK to take up the latest change"}
}

"waiting before NACK reports": test.#ComponentStatus & _obj & {
	parameter: {}
	expect: {healthy: false, message: "Waiting for NACK to make the object store: check that the nats addon runs on this cluster, with NACK in control-loop mode"}
}
