import "vela/test"

_stream: {
	definition: "nats/v1alpha1/stream"
	context: {name: "orders", namespace: "shop", appName: "shop"}
}

"a stream named for the component, on file storage with one replica, kept when the Application goes": test.#ComponentRender & _stream & {
	parameter: subjects: ["orders.>"]
	expect: output: {
		apiVersion: "jetstream.nats.io/v1beta2"
		kind:       "Stream"
		metadata: {name: "orders", namespace: "shop"}
		spec: {
			name: "orders"
			subjects: ["orders.>"]
			storage:       "file"
			replicas:      1
			retention:     "limits"
			discard:       "old"
			preventDelete: true
		} @exact()
	}
}

"its limits, in NATS's units": test.#ComponentRender & _stream & {
	parameter: {
		name: "ORDERS"
		subjects: ["orders.*", "refunds.*"]
		description:       "Orders and refunds"
		replicas:          3
		retention:         "workqueue"
		maxAge:            "72h"
		maxBytes:          "10Gi"
		maxMsgs:           1000000
		maxMsgsPerSubject: 10
		discard:           "new"
		duplicateWindow:   "2m"
		account:           "shop-nats"
		keep:              false
	}
	expect: output: spec: {
		name: "ORDERS"
		subjects: ["orders.*", "refunds.*"]
		description:       "Orders and refunds"
		storage:           "file"
		replicas:          3
		retention:         "workqueue"
		maxAge:            "72h"
		maxBytes:          10737418240
		maxMsgs:           1000000
		maxMsgsPerSubject: 10
		discard:           "new"
		duplicateWindow:   "2m"
		account:           "shop-nats"
		preventDelete:     false
	} @exact()
}

"maxBytes in decimal units and plain bytes": test.#ComponentRender & _stream & {
	parameter: {subjects: ["a"], maxBytes: "500M"}
	expect: output: spec: maxBytes: 500000000
}

"the advanced switches, sources and servers": test.#ComponentRender & _stream & {
	parameter: {
		subjects: ["orders.>"]
		storage:     "memory"
		compression: "s2"
		allowDirect: true
		denyDelete:  true
		denyPurge:   true
		sources: [{name: "ORDERS_EU", filterSubject: "orders.eu.>"}, {name: "ORDERS_US"}]
		servers: ["nats://nats.edge.svc:4222"]
	}
	expect: output: spec: {
		storage:     "memory"
		compression: "s2"
		allowDirect: true
		denyDelete:  true
		denyPurge:   true
		sources: [{name: "ORDERS_EU", filterSubject: "orders.eu.>"}, {name: "ORDERS_US"}] @exact()
		servers: ["nats://nats.edge.svc:4222"]
	}
}

"a mirror takes no subjects": test.#ComponentRender & _stream & {
	parameter: mirror: {name: "ORDERS", filterSubject: "orders.eu.>"}
	expect: output: spec: {
		mirror: {name: "ORDERS", filterSubject: "orders.eu.>"} @exact()
		subjects?: _|_
	}
}

"refuses a stream with no subjects and no mirror": test.#ComponentRender & _stream & {
	parameter: {}
	expect: error: =~"a stream needs subjects to take messages on, or a mirror to copy"
}

"refuses an empty subjects list": test.#ComponentRender & _stream & {
	parameter: subjects: []
	expect: error: =~"a stream needs subjects to take messages on, or a mirror to copy"
}

"refuses subjects on a mirror": test.#ComponentRender & _stream & {
	parameter: {subjects: ["orders.>"], mirror: name: "ORDERS"}
	expect: error: =~"a mirror takes no subjects: it copies its stream's"
}

"refuses a stream name with a dot": test.#ComponentRender & _stream & {
	parameter: {name: "shop.orders", subjects: ["orders.>"]}
	expect: error: =~"shop\\.orders"
}

"refuses a subject with a space": test.#ComponentRender & _stream & {
	parameter: subjects: ["orders new"]
	expect: error: =~"orders new"
}

"refuses two replicas": test.#ComponentRender & _stream & {
	parameter: {subjects: ["orders.>"], replicas: 2}
	expect: error: =~"replicas"
}

"refuses a max age that isn't a duration": test.#ComponentRender & _stream & {
	parameter: {subjects: ["orders.>"], maxAge: "3 days"}
	expect: error: =~"3 days"
}

"refuses a size NATS can't read": test.#ComponentRender & _stream & {
	parameter: {subjects: ["orders.>"], maxBytes: "1.5Gi"}
	expect: error: =~"1\\.5Gi"
}

_observed: {
	_gen:    *1 | int
	_status: *"True" | string
	_reason: *"Ready" | string
	_msg:    *"Stream successfully created or updated." | string
	output: {
		metadata: generation: _gen
		spec: {
			name: "ORDERS"
			subjects: ["orders.>"]
			storage:  "file"
			replicas: *3 | int
			maxAge:   *"72h" | string
		}
		status: {
			observedGeneration: 1
			conditions: [{type: "Ready", status: _status, reason: _reason, message: _msg, lastTransitionTime: "2026-12-15T10:00:00Z"}]
		}
	}
}

"healthy once NACK has made it, saying what it holds": test.#ComponentStatus & _stream & {
	parameter: {name: "ORDERS", subjects: ["orders.>"], replicas: 3, maxAge: "72h"}
	observed: _observed
	expect: {
		healthy: true
		message: "Stream ORDERS on orders.>: file, 3 replicas, max age 72h"
		details: {stream: "ORDERS", subjects: "orders.>", storage: "file", replicas: "3", account: ""}
	}
}

"one replica and no max age": test.#ComponentStatus & _stream & {
	parameter: {name: "ORDERS", subjects: ["orders.>"]}
	observed: _observed & {output: spec: {replicas: 1, maxAge: ""}}
	expect: message: "Stream ORDERS on orders.>: file, 1 replica"
}

"unhealthy with NATS's error when NACK can't make it": test.#ComponentStatus & _stream & {
	parameter: {name: "ORDERS", subjects: ["orders.>"], replicas: 3}
	observed: _observed & {_status: "False", _reason: "Errored", _msg: "create or update stream: nats: insufficient resources"}
	expect: {
		healthy: false
		message: "create or update stream: nats: insufficient resources"
	}
}

"unhealthy while Ready is for an older generation": test.#ComponentStatus & _stream & {
	parameter: {name: "ORDERS", subjects: ["orders.>"]}
	observed: _observed & {_gen: 2}
	expect: {
		healthy: false
		message: "Waiting for NACK to take up the latest change"
	}
}

"waiting before NACK reports": test.#ComponentStatus & _stream & {
	parameter: {name: "ORDERS", subjects: ["orders.>"]}
	expect: {
		healthy: false
		message: "Waiting for NACK to make the stream: check that the nats addon runs on this cluster"
	}
}

"waiting while NACK reconciles": test.#ComponentStatus & _stream & {
	parameter: {name: "ORDERS", subjects: ["orders.>"]}
	observed: _observed & {_status: "Unknown", _reason: "Reconciling", _msg: "Starting reconciliation"}
	expect: {
		healthy: false
		message: "Waiting for NACK to make the stream"
	}
}
