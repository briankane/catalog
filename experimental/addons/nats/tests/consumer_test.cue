import "vela/test"

_worker: {
	apiVersion: "apps/v1"
	kind:       "Deployment"
	metadata: name: "order-worker"
	spec: template: spec: containers: [
		{name: "worker", image: "shop/worker:1", env: [{name: "LOG_LEVEL", value: "info"}]},
		{name: "proxy", image: "envoy:1"},
	]
}

_cons: {
	definition: "nats/v1alpha1/consumer"
	context: {name: "order-worker", namespace: "shop"}
	workload: *_worker | {...}
}

"a durable pull consumer named for the component, and its names in the first container's env": test.#TraitRender & _cons & {
	parameter: stream: "ORDERS"
	expect: {
		outputs: consumer: {
			apiVersion: "jetstream.nats.io/v1beta2"
			kind:       "Consumer"
			metadata: name: "order-worker"
			spec: {
				streamName:    "ORDERS"
				durableName:   "order-worker"
				ackPolicy:     "explicit"
				deliverPolicy: "all"
				// NACK's CRD defaults ackWait to 1ns, which redelivers every message at once: NATS's own 30s is set.
				ackWait: "30s"
			} @exact()
		}
		output: spec: template: spec: containers: [{
			name: "worker"
			env: [{name: "LOG_LEVEL", value: "info"}, {name: "NATS_STREAM", value: "ORDERS"}, {name: "NATS_CONSUMER", value: "order-worker"}] @exact()
		}, {
			name: "proxy"
			env?: _|_
		}] @exact()
	}
}

"its filters, acks, redelivery and account": test.#TraitRender & _cons & {
	parameter: {
		stream:      "ORDERS"
		durableName: "orders-eu"
		filterSubjects: ["orders.eu.>"]
		ackPolicy:     "all"
		deliverPolicy: "new"
		ackWait:       "30s"
		maxDeliver:    5
		maxAckPending: 100
		backoff: ["1s", "5s", "30s"]
		replicas:          3
		inactiveThreshold: "1h"
		description:       "EU orders"
		account:           "shop-nats"
		servers: ["nats://nats.edge.svc:4222"]
	}
	expect: outputs: consumer: spec: {
		streamName:  "ORDERS"
		durableName: "orders-eu"
		filterSubjects: ["orders.eu.>"]
		ackPolicy:     "all"
		deliverPolicy: "new"
		ackWait:       "30s"
		maxDeliver:    5
		maxAckPending: 100
		backoff: ["1s", "5s", "30s"]
		replicas:          3
		inactiveThreshold: "1h"
		description:       "EU orders"
		account:           "shop-nats"
		servers: ["nats://nats.edge.svc:4222"]
	} @exact()
}

"a start sequence and a start time": test.#TraitRender & _cons & {
	parameter: {stream: "ORDERS", deliverPolicy: "byStartSequence", startSequence: 1000}
	expect: outputs: consumer: spec: {deliverPolicy: "byStartSequence", optStartSeq: 1000}
}

"a start time": test.#TraitRender & _cons & {
	parameter: {stream: "ORDERS", deliverPolicy: "byStartTime", startTime: "2026-12-01T00:00:00Z"}
	expect: outputs: consumer: spec: {deliverPolicy: "byStartTime", optStartTime: "2026-12-01T00:00:00Z"}
}

"a push consumer delivers to a subject": test.#TraitRender & _cons & {
	parameter: {stream: "ORDERS", deliverSubject: "deliver.orders", deliverGroup: "workers"}
	expect: outputs: consumer: spec: {deliverSubject: "deliver.orders", deliverGroup: "workers"}
}

"env false leaves the workload alone": test.#TraitRender & _cons & {
	parameter: {stream: "ORDERS", env: false}
	expect: output: spec: template: spec: containers: [{name: "worker", env: [{name: "LOG_LEVEL", value: "info"}] @exact()}, {name: "proxy", env?: _|_}] @exact()
}

"a StatefulSet's first container": test.#TraitRender & _cons & {
	workload: {apiVersion: "apps/v1", kind: "StatefulSet", metadata: name: "order-worker", spec: template: spec: containers: [{name: "main", image: "x"}]}
	parameter: stream: "ORDERS"
	expect: output: spec: template: spec: containers: [{name: "main"}]
}

"refuses a start sequence without byStartSequence": test.#TraitRender & _cons & {
	parameter: {stream: "ORDERS", startSequence: 10}
	expect: error: =~"startSequence is for deliverPolicy byStartSequence"
}

"refuses byStartSequence without a start sequence": test.#TraitRender & _cons & {
	parameter: {stream: "ORDERS", deliverPolicy: "byStartSequence"}
	expect: error: =~"deliverPolicy byStartSequence needs startSequence"
}

"refuses byStartTime without a start time": test.#TraitRender & _cons & {
	parameter: {stream: "ORDERS", deliverPolicy: "byStartTime"}
	expect: error: =~"deliverPolicy byStartTime needs startTime"
}

"refuses a start time without byStartTime": test.#TraitRender & _cons & {
	parameter: {stream: "ORDERS", startTime: "2026-12-01T00:00:00Z"}
	expect: error: =~"startTime is for deliverPolicy byStartTime"
}

"refuses a deliver group without a deliver subject": test.#TraitRender & _cons & {
	parameter: {stream: "ORDERS", deliverGroup: "workers"}
	expect: error: =~"deliverGroup is for a push consumer: set deliverSubject too"
}

"refuses a durable name with a dot": test.#TraitRender & _cons & {
	parameter: {stream: "ORDERS", durableName: "orders.eu"}
	expect: error: =~"orders\\.eu"
}

"refuses a backoff that isn't a duration": test.#TraitRender & _cons & {
	parameter: {stream: "ORDERS", backoff: ["soon"]}
	expect: error: =~"soon"
}

"healthy once NACK has made it, saying how it delivers": test.#TraitStatus & _cons & {
	parameter: stream: "ORDERS"
	observed: outputs: consumer: {
		metadata: generation: 1
		spec: {streamName: "ORDERS", durableName: "order-worker", ackPolicy: "explicit", filterSubjects: ["orders.>"]}
		status: {observedGeneration: 1, conditions: [{type: "Ready", status: "True", reason: "Ready", message: "Consumer successfully created or updated."}]}
	}
	expect: {
		healthy: true
		message: "Pull consumer order-worker on ORDERS, explicit ack"
		details: {stream: "ORDERS", consumer: "order-worker", filterSubjects: "orders.>"}
	}
}

"a push consumer says where it delivers": test.#TraitStatus & _cons & {
	parameter: {stream: "ORDERS", deliverSubject: "deliver.orders"}
	observed: outputs: consumer: {
		metadata: generation: 1
		spec: {streamName: "ORDERS", durableName: "order-worker", ackPolicy: "none", deliverSubject: "deliver.orders"}
		status: {observedGeneration: 1, conditions: [{type: "Ready", status: "True", reason: "Ready"}]}
	}
	expect: message: "Push consumer order-worker on ORDERS, delivering to deliver.orders, no ack"
}

"unhealthy with NATS's error, such as a stream not there yet": test.#TraitStatus & _cons & {
	parameter: stream: "ORDERS"
	observed: outputs: consumer: {
		metadata: generation: 1
		spec: {streamName: "ORDERS", durableName: "order-worker"}
		status: conditions: [{type: "Ready", status: "False", reason: "Errored", message: "create or update consumer: nats: stream not found"}]
	}
	expect: {healthy: false, message: "create or update consumer: nats: stream not found"}
}

"unhealthy while Ready is for an older generation": test.#TraitStatus & _cons & {
	parameter: stream: "ORDERS"
	observed: outputs: consumer: {
		metadata: generation: 2
		spec: {streamName: "ORDERS", durableName: "order-worker"}
		status: {observedGeneration: 1, conditions: [{type: "Ready", status: "True", reason: "Ready"}]}
	}
	expect: {healthy: false, message: "Waiting for NACK to take up the latest change"}
}

"waiting before NACK reports": test.#TraitStatus & _cons & {
	parameter: stream: "ORDERS"
	observed: outputs: consumer: {metadata: generation: 1, spec: {streamName: "ORDERS", durableName: "order-worker"}}
	expect: {healthy: false, message: "Waiting for NACK to make consumer order-worker on ORDERS"}
}
