import "vela/test"

_vb: {
	definition: "rabbitmq-operator/v1alpha1/vhost"
	context: {name: "orders", appName: "orders-messaging", namespace: "orders", appNamespace: "orders"}
}
_v: _vb & {parameter: cluster: name: "events"}
_vn: _v & {parameter: cluster: namespace: "rabbitmq"}

"renders a vhost on the cluster, quorum queues by default, retained on the broker when the component goes": test.#ComponentRender & _vn & {
	expect: output: {
		apiVersion: "rabbitmq.com/v1beta1"
		kind:       "Vhost"
		metadata: name: "orders"
		spec: {
			name: "orders"
			rabbitmqClusterReference: {name: "events", namespace: "rabbitmq"} @exact()
			defaultQueueType: "quorum"
			deletionPolicy:   "retain"
		} @exact()
	}
}

"name, defaultQueueType and deletionPolicy delete": test.#ComponentRender & _v & {
	parameter: {name: "orders-prod", defaultQueueType: "classic", deletionPolicy: "delete"}
	expect: output: spec: {name: "orders-prod", defaultQueueType: "classic", deletionPolicy: "delete"}
}

"a cluster in the Application's namespace needs no namespace": test.#ComponentRender & _v & {
	expect: output: spec: rabbitmqClusterReference: {name: "events"} @exact()
}

"refuses a cluster name Kubernetes wouldn't take": test.#ComponentRender & _vb & {
	parameter: cluster: name: "Events"
	expect: error: =~"name"
}

"healthy once Ready, with the vhost in its details": test.#ComponentStatus & _v & {
	observed: output: {metadata: generation: 1, status: {observedGeneration: 1, conditions: [{type: "Ready", status: "True"}]}}
	expect: {healthy: true, message: "Vhost ready", details: vhost: "orders"}
}

"unhealthy with the topology operator's reason when it can't apply it": test.#ComponentStatus & _v & {
	observed: output: {metadata: generation: 1, status: {observedGeneration: 1, conditions: [{type: "Ready", status: "False", reason: "FailedCreateOrUpdate", message: "cluster rabbitmq/events doesn't allow namespace orders"}]}}
	expect: {healthy: false, message: "The topology operator can't apply it: cluster rabbitmq/events doesn't allow namespace orders"}
}

"unhealthy until the topology operator takes up the spec": test.#ComponentStatus & _v & {
	observed: output: {metadata: generation: 2, status: {observedGeneration: 1, conditions: [{type: "Ready", status: "True"}]}}
	expect: {healthy: false, message: "Waiting for the topology operator to take up the spec"}
}
