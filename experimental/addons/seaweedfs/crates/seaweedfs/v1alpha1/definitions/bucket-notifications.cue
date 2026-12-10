"bucket-notifications": {
	type:        "trait"
	description: "Sends a bucket's object events (created, updated, deleted, renamed) to a webhook or a Kafka topic."
	attributes: {
		appliesToWorkloads: ["buckets.seaweed.seaweedfs.com"]
		podDisruptive: false
		status: {
			healthPolicy: #"""
				_ready: [if context.outputs.notifications.status != _|_ if context.outputs.notifications.status.conditions != _|_ for c in context.outputs.notifications.status.conditions if c.type == "Ready" if c.status == "True" {c}]
				isHealth: len(_ready) > 0
				"""#
			customStatus: #"""
				_conds: [if context.outputs.notifications.status != _|_ if context.outputs.notifications.status.conditions != _|_ for c in context.outputs.notifications.status.conditions {c}]
				_ready: [for c in _conds if c.type == "Ready" {c}]
				// Before the operator sets Ready, the conditions it did set say why.
				_why: [if len(_ready) == 0 for c in _conds if c.message != _|_ if c.message != "" {c.message}]
				_conflict: [for c in _conds if c.type == "RuleConflict" if c.status == "True" if c.message != _|_ {c.message}]
				message: [
					for c in _ready if c.status == "True" {"Ready"},
					for m in _conflict {m},
					for c in _ready if c.message != _|_ if c.message != "" {c.message},
					for c in _ready if c.reason != _|_ {c.reason},
					for m in _why {m},
					"Waiting for the SeaweedFS operator",
				][0]
				"""#
			details: #"""
				rules: "\(len(context.outputs.notifications.spec.rules))"
				if context.outputs.notifications.status != _|_ if context.outputs.notifications.status.appliedRules != _|_ {appliedRules: "\(context.outputs.notifications.status.appliedRules)"}
				"""#
		}
	}
}

template: {
	outputs: notifications: {
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "BucketNotification"
		metadata: name: context.name
		spec: {
			// The component's Bucket, in the same namespace.
			bucketRef: name: context.name
			rules: [for r in parameter.rules {
				name: r.name
				if r.prefix != _|_ {prefix: r.prefix}
				if r.events != _|_ {eventTypes: r.events}
				destination: {
					if r.webhook != _|_ {
						webhook: {
							endpoint: r.webhook.endpoint
							if r.webhook.tokenSecret != _|_ {bearerTokenSecretRef: {name: r.webhook.tokenSecret.name, key: r.webhook.tokenSecret.key}}
						}
					}
					if r.kafka != _|_ {
						kafka: {
							brokers: r.kafka.brokers
							topic:   r.kafka.topic
							if r.kafka.credentialsSecret != _|_ {credentialsSecretRef: name: r.kafka.credentialsSecret}
						}
					}
				}
			}]
		}
	}

	if len(parameter.rules) == 0 {
		_refuseNone: "rules needs at least one rule": true & false
	}
	_destinations: [for r in parameter.rules if (r.webhook != _|_) == (r.kafka != _|_) {r.name}]
	if len(_destinations) > 0 {
		_refuse: "rule \(_destinations[0]) needs exactly one of webhook or kafka": true & false
	}

	parameter: {
		// +usage=Where each kind of event goes
		// +ui:label=Rules
		// +ui:rowKey=name
		// +ui:itemLabel=name
		rules: [...{
			// +usage=The rule's name, unique in the bucket
			// +ui:label=Name
			name: string & =~"."
			// +usage=Only objects whose keys start with this. Default: every object
			// +ui:label=Prefix
			// +ui:placeholder=images/
			prefix?: string
			// +usage=The events to send. Default: all of them
			// +ui:label=Events
			events?: [...("create" | "update" | "delete" | "rename")]
			// +usage=POST each event to a URL
			// +ui:label=Webhook
			webhook?: {
				// +usage=The URL, http or https
				// +ui:label=Endpoint
				// +ui:placeholder=https://hooks.example.com/uploads
				endpoint: string & =~"^https?://"
				// +usage=A key of a Secret in the Application's namespace holding a bearer token for the Authorization header
				// +ui:label=Token Secret
				tokenSecret?: {
					// +usage=The Secret's name
					// +ui:label=Name
					name: string & =~"."
					// +usage=The key holding the token
					// +ui:label=Key
					key: *"token" | string
				}
			}
			// +usage=Publish each event to a Kafka topic
			// +ui:label=Kafka
			kafka?: {
				// +usage=Broker addresses, host:port
				// +ui:label=Brokers
				// +ui:placeholder=kafka.messaging:9092
				brokers: [string, ...string]
				// +usage=The topic
				// +ui:label=Topic
				topic: string & =~"."
				// +usage=A Secret in the Application's namespace with the connection's SASL or TLS material, under the keys SeaweedFS reads: sasl_username, sasl_password, sasl_mechanism, tls_ca_cert, tls_client_cert, tls_client_key
				// +ui:label=Credentials Secret
				credentialsSecret?: string
			}
		}]
	}
}
