consumer: {
	type:        "trait"
	alias:       "NATS Consumer"
	description: "A durable JetStream consumer for the workload, on a stream, which NACK makes and keeps in step: where it starts, how it acknowledges and redelivers. Its stream and consumer names go into the workload's first container as NATS_STREAM and NATS_CONSUMER. Its health is the consumer's."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps"]
		podDisruptive: true
		status: {
			healthPolicy: #"""
				_c: context.outputs.consumer
				_s: *_c.status | {}
				isHealth: len([for c in *_s.conditions | [] if c.type == "Ready" && c.status == "True" {c}]) > 0 && (*_s.observedGeneration | -1) == (*_c.metadata.generation | 0)
				"""#
			customStatus: #"""
				_c: context.outputs.consumer
				_s: *_c.status | {}
				_ready: [for c in *_s.conditions | [] if c.type == "Ready" {c}]
				_current: (*_s.observedGeneration | -1) == (*_c.metadata.generation | 0)
				_name: "\(_c.spec.durableName) on \(_c.spec.streamName)"
				_ack: [if (*_c.spec.ackPolicy | "none") == "none" {"no ack"}, "\(_c.spec.ackPolicy) ack"][0]
				message: [
					if len(_ready) == 0 {"Waiting for NACK to make consumer \(_name)"},
					for c in _ready if c.status == "False" {[if c.message != _|_ if c.message != "" {c.message}, c.reason][0]},
					for c in _ready if c.status != "True" {"Waiting for NACK to make consumer \(_name)"},
					if !_current {"Waiting for NACK to take up the latest change"},
					if _c.spec.deliverSubject != _|_ {"Push consumer \(_name), delivering to \(_c.spec.deliverSubject), \(_ack)"},
					"Pull consumer \(_name), \(_ack)",
				][0]
				"""#
			details: #"""
				import "strings"

				stream: context.outputs.consumer.spec.streamName
				consumer: context.outputs.consumer.spec.durableName
				filterSubjects: strings.Join(*context.outputs.consumer.spec.filterSubjects | [], ", ")
				"""#
		}
	}
}

template: {
	// Concrete, so the env patch below matches the container by name.
	_durable: [if parameter.durableName != _|_ {parameter.durableName}, context.name][0]
	_first: context.output.spec.template.spec.containers[0].name

	errs: [
		if parameter.startSequence != _|_ if parameter.deliverPolicy != "byStartSequence" {"startSequence is for deliverPolicy byStartSequence"},
		if parameter.startSequence == _|_ if parameter.deliverPolicy == "byStartSequence" {"deliverPolicy byStartSequence needs startSequence: the stream sequence to start at"},
		if parameter.startTime != _|_ if parameter.deliverPolicy != "byStartTime" {"startTime is for deliverPolicy byStartTime"},
		if parameter.startTime == _|_ if parameter.deliverPolicy == "byStartTime" {"deliverPolicy byStartTime needs startTime: the time to start at"},
		if parameter.deliverGroup != _|_ if parameter.deliverSubject == _|_ {"deliverGroup is for a push consumer: set deliverSubject too"},
	]

	outputs: consumer: {
		apiVersion: "jetstream.nats.io/v1beta2"
		kind:       "Consumer"
		metadata: name: context.name
		spec: {
			streamName:    parameter.stream
			durableName:   _durable
			ackPolicy:     parameter.ackPolicy
			deliverPolicy: parameter.deliverPolicy
			if parameter.description != _|_ {description: parameter.description}
			if parameter.filterSubjects != _|_ {filterSubjects: parameter.filterSubjects}
			if parameter.startSequence != _|_ {optStartSeq: parameter.startSequence}
			if parameter.startTime != _|_ {optStartTime: parameter.startTime}
			// NACK's CRD would default it to 1ns, which redelivers every message at once.
			ackWait: parameter.ackWait
			if parameter.maxDeliver != _|_ {maxDeliver: parameter.maxDeliver}
			if parameter.maxAckPending != _|_ {maxAckPending: parameter.maxAckPending}
			if parameter.backoff != _|_ {backoff: parameter.backoff}
			if parameter.replicas != _|_ {replicas: parameter.replicas}
			if parameter.inactiveThreshold != _|_ {inactiveThreshold: parameter.inactiveThreshold}
			if parameter.deliverSubject != _|_ {deliverSubject: parameter.deliverSubject}
			if parameter.deliverGroup != _|_ {deliverGroup: parameter.deliverGroup}
			if parameter.account != _|_ {account: parameter.account}
			if parameter.servers != _|_ {servers: parameter.servers}
		}
	}

	patch: {
		if parameter.env {
			spec: template: spec: {
				// +patchKey=name
				containers: [{
					name: _first
					// +patchKey=name
					env: [{name: "NATS_STREAM", value: parameter.stream}, {name: "NATS_CONSUMER", value: _durable}]
				}]
			}
		}
	}

	parameter: {
		// +usage=The stream's name in NATS, such as a stream component's name or the name it gives
		// +ui:label=Stream
		// +ui:placeholder=ORDERS
		stream: =~"^[^.*>\\s/\\\\]{1,255}$"
		// +usage=The consumer's name in NATS. Default: the component's name
		// +ui:label=Durable Name
		durableName?: =~"^[^.*>\\s/\\\\]{1,255}$"
		// +usage=What the consumer is for
		// +ui:advanced
		// +ui:label=Description
		description?: string
		// +usage=Only the stream's messages on these subjects, such as orders.eu.>. Default: all of them
		// +ui:label=Filter Subjects
		filterSubjects?: [...=~"^[^\\s]+$"]
		// +usage=explicit: the app acknowledges each message. all: acknowledging one acknowledges those before it. none: no acknowledgement, nothing redelivered
		// +ui:label=Ack Policy
		// +ui:optionLabel=explicit:Explicit
		// +ui:optionLabel=all:All
		// +ui:optionLabel=none:None
		ackPolicy: *"explicit" | "all" | "none"
		// +usage=Where it starts in the stream: all its messages, the last, only new ones, from a sequence or a time, or the last on each subject
		// +ui:label=Deliver Policy
		// +ui:optionLabel=all:All
		// +ui:optionLabel=last:Last
		// +ui:optionLabel=new:New
		// +ui:optionLabel=byStartSequence:From a sequence
		// +ui:optionLabel=byStartTime:From a time
		// +ui:optionLabel=lastPerSubject:Last per subject
		deliverPolicy: *"all" | "last" | "new" | "byStartSequence" | "byStartTime" | "lastPerSubject"
		// +usage=The stream sequence to start at, with deliverPolicy byStartSequence
		// +ui:label=Start Sequence
		// +ui:showWhen=deliverPolicy == "byStartSequence"
		startSequence?: int & >=1
		// +usage=The time to start at, RFC 3339, with deliverPolicy byStartTime, such as 2026-12-01T00:00:00Z
		// +ui:label=Start Time
		// +ui:placeholder=2026-12-01T00:00:00Z
		// +ui:showWhen=deliverPolicy == "byStartTime"
		startTime?: =~"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\\.[0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$"
		// +usage=How long NATS waits for an acknowledgement before redelivering, such as 1m. Default: 30s
		// +ui:label=Ack Wait
		// +ui:type=Duration
		ackWait: *"30s" | =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
		// +usage=How many times a message is delivered before NATS gives up on it. Default: no limit
		// +ui:label=Max Deliver
		maxDeliver?: int & >=1
		// +usage=How many messages may wait unacknowledged at once. Default: NATS's, 1000
		// +ui:advanced
		// +ui:label=Max Ack Pending
		maxAckPending?: int & >=1
		// +usage=Waits between redeliveries, one per attempt, such as 1s, 5s, 30s. Overrides ackWait
		// +ui:advanced
		// +ui:label=Backoff
		backoff?: [...=~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"]
		// +usage=Copies of the consumer's state. Default: the stream's
		// +ui:advanced
		// +ui:label=Replicas
		replicas?: 1 | 3 | 5
		// +usage=How long the consumer may go unused before NATS removes it, such as 1h. Default: never
		// +ui:advanced
		// +ui:label=Inactive Threshold
		// +ui:type=Duration
		inactiveThreshold?: =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
		// +usage=Makes it a push consumer, delivering to this subject rather than waiting for the app to pull
		// +ui:advanced
		// +ui:label=Deliver Subject
		deliverSubject?: =~"^[^\\s*>]+$"
		// +usage=A queue group sharing a push consumer's messages, with deliverSubject
		// +ui:advanced
		// +ui:label=Deliver Group
		deliverGroup?: =~"^[^\\s.*>]+$"
		// +usage=An account component's name in this namespace, whose credentials NACK connects with. Needed when the addon runs with auth
		// +ui:label=Account
		account?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=NATS servers to make the consumer on, for a NATS that isn't the addon's, such as nats://nats.edge.svc:4222
		// +ui:advanced
		// +ui:label=Servers
		servers?: [...=~"^(nats|tls)://[^\\s]+$"]
		// +usage=Put the stream and consumer names into the workload's first container, as NATS_STREAM and NATS_CONSUMER
		// +ui:advanced
		// +ui:label=Set Env
		env: *true | bool
	}
}
