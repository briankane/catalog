import "vela/test"

_kv: {
	definition: "nats/v1alpha1/key-value"
	context: {name: "config", namespace: "shop", appName: "shop"}
}

"a bucket named for the component, one value per key, on file storage, kept when the Application goes": test.#ComponentRender & _kv & {
	parameter: {}
	expect: output: {
		apiVersion: "jetstream.nats.io/v1beta2"
		kind:       "KeyValue"
		metadata: {name: "config", namespace: "shop"}
		spec: {
			bucket:        "config"
			history:       1
			storage:       "file"
			replicas:      1
			preventDelete: true
		} @exact()
	}
}

"its history, limits and account": test.#ComponentRender & _kv & {
	parameter: {
		bucket:       "shop_config"
		description:  "Feature flags"
		history:      5
		ttl:          "24h"
		maxBytes:     "1Gi"
		maxValueSize: "1Mi"
		storage:      "memory"
		replicas:     3
		compression:  true
		account:      "shop-nats"
		servers: ["nats://nats.edge.svc:4222"]
		keep: false
	}
	expect: output: spec: {
		bucket:       "shop_config"
		description:  "Feature flags"
		history:      5
		ttl:          "24h"
		maxBytes:     1073741824
		maxValueSize: 1048576
		storage:      "memory"
		replicas:     3
		compression:  true
		account:      "shop-nats"
		servers: ["nats://nats.edge.svc:4222"]
		preventDelete: false
	} @exact()
}

"refuses a bucket name NATS can't use": test.#ComponentRender & _kv & {
	parameter: bucket: "shop.config"
	expect: error: =~"shop\\.config"
}

"refuses more than 64 values of history": test.#ComponentRender & _kv & {
	parameter: history: 65
	expect: error: =~"history"
}

"refuses a ttl that isn't a duration": test.#ComponentRender & _kv & {
	parameter: ttl: "a day"
	expect: error: =~"a day"
}

_observed: {
	_gen:    *1 | int
	_status: *"True" | string
	_reason: *"Ready" | string
	_msg:    *"KeyValue successfully created or updated." | string
	output: {
		metadata: generation: _gen
		spec: {bucket: "config", history: *5 | int, storage: "file", replicas: *1 | int}
		status: {
			observedGeneration: 1
			conditions: [{type: "Ready", status: _status, reason: _reason, message: _msg, lastTransitionTime: "2026-12-15T10:00:00Z"}]
		}
	}
}

"healthy once NACK has made it": test.#ComponentStatus & _kv & {
	parameter: history: 5
	observed: _observed
	expect: {
		healthy: true
		message: "Bucket config, history 5, file, 1 replica"
		details: {bucket: "config", account: ""}
	}
}

"unhealthy with NATS's error": test.#ComponentStatus & _kv & {
	parameter: {}
	observed: _observed & {_status: "False", _reason: "Errored", _msg: "create or update key-value: nats: authorization violation"}
	expect: {healthy: false, message: "create or update key-value: nats: authorization violation"}
}

"unhealthy while Ready is for an older generation": test.#ComponentStatus & _kv & {
	parameter: {}
	observed: _observed & {_gen: 3}
	expect: {healthy: false, message: "Waiting for NACK to take up the latest change"}
}

"waiting before NACK reports": test.#ComponentStatus & _kv & {
	parameter: {}
	expect: {healthy: false, message: "Waiting for NACK to make the bucket: check that the nats addon runs on this cluster, with NACK in control-loop mode"}
}
