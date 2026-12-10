import "vela/test"

_notify: {
	definition: "seaweedfs/v1alpha1/bucket-notifications"
	context: {name: "uploads", namespace: "shop"}
	workload: {apiVersion: "seaweed.seaweedfs.com/v1", kind: "Bucket", metadata: name: "uploads"}
}

"sends events to a webhook, its token by Secret reference": test.#TraitRender & _notify & {
	parameter: rules: [{name: "thumbnails", prefix: "images/", events: ["create"], webhook: {endpoint: "https://hooks.example.com/uploads", tokenSecret: name: "hook-token"}}]
	expect: outputs: notifications: {
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "BucketNotification"
		metadata: name: "uploads"
		spec: {
			bucketRef: name: "uploads"
			rules: [{
				name:   "thumbnails"
				prefix: "images/"
				eventTypes: ["create"]
				destination: {webhook: {endpoint: "https://hooks.example.com/uploads", bearerTokenSecretRef: {name: "hook-token", key: "token"}}}
			}] @exact()
		}
	}
}

"publishes events to Kafka, every event when none are named": test.#TraitRender & _notify & {
	parameter: rules: [{name: "audit", kafka: {brokers: ["kafka.messaging:9092"], topic: "uploads", credentialsSecret: "kafka-auth"}}]
	expect: outputs: notifications: spec: rules: [{
		name: "audit"
		eventTypes?: _|_
		prefix?:     _|_
		destination: {kafka: {brokers: ["kafka.messaging:9092"], topic: "uploads", credentialsSecretRef: name: "kafka-auth"}, webhook?: _|_}
	}]
}

"refuses a rule with both destinations": test.#TraitRender & _notify & {
	parameter: rules: [{name: "both", webhook: endpoint: "https://h.example.com", kafka: {brokers: ["k:9092"], topic: "t"}}]
	expect: error: =~"rule both needs exactly one of webhook or kafka"
}

"refuses a rule with no destination": test.#TraitRender & _notify & {
	parameter: rules: [{name: "none"}]
	expect: error: =~"rule none needs exactly one of webhook or kafka"
}

"refuses an event S3 doesn't send": test.#TraitRender & _notify & {
	parameter: rules: [{name: "x", events: ["copy"], webhook: endpoint: "https://h.example.com"}]
	expect: error: =~"copy"
}

"refuses a webhook that isn't http": test.#TraitRender & _notify & {
	parameter: rules: [{name: "x", webhook: endpoint: "ftp://h.example.com"}]
	expect: error: =~"ftp"
}

"healthy once the operator applies the rules": test.#TraitStatus & _notify & {
	parameter: rules: [{name: "audit", kafka: {brokers: ["k:9092"], topic: "t"}}]
	observed: outputs: notifications: status: {appliedRules: 1, conditions: [{type: "Ready", status: "True"}]}
	expect: {healthy: true, message: "Ready", details: {rules: "1", appliedRules: "1"}}
}

"a clash with another notification says so": test.#TraitStatus & _notify & {
	parameter: rules: [{name: "audit", kafka: {brokers: ["k:9092"], topic: "t"}}]
	observed: outputs: notifications: status: conditions: [
		{type: "Ready", status: "False", reason: "RuleConflict", message: "rules conflict"},
		{type: "RuleConflict", status: "True", message: "rule audit overlaps BucketNotification other"},
	]
	expect: {healthy: false, message: "rule audit overlaps BucketNotification other"}
}

"waits for the operator before it reports anything": test.#TraitStatus & _notify & {
	parameter: rules: [{name: "audit", kafka: {brokers: ["k:9092"], topic: "t"}}]
	observed: outputs: notifications: {}
	expect: {healthy: false, message: "Waiting for the SeaweedFS operator"}
}
