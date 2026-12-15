import (
	"regexp"
	"strconv"
)

stream: {
	type:        "component"
	alias:       "NATS Stream"
	description: "A JetStream stream on the addon's NATS, which NACK makes and keeps in step: the subjects it takes, how long it keeps messages and on how many servers. Kept in NATS when the Application goes, unless keep is false."
	attributes: {
		workload: {
			definition: {
				apiVersion: "jetstream.nats.io/v1beta2"
				kind:       "Stream"
			}
			type: "streams.jetstream.nats.io"
		}
		status: {
			healthPolicy: #"""
				_s: *context.output.status | {}
				isHealth: len([for c in *_s.conditions | [] if c.type == "Ready" && c.status == "True" {c}]) > 0 && (*_s.observedGeneration | -1) == (*context.output.metadata.generation | 0)
				"""#
			customStatus: #"""
				import "strings"

				_o: context.output
				_s: *_o.status | {}
				_ready: [for c in *_s.conditions | [] if c.type == "Ready" {c}]
				_current: (*_s.observedGeneration | -1) == (*_o.metadata.generation | 0)
				_name: *_o.spec.name | context.name
				_r: *_o.spec.replicas | 1
				_age: *_o.spec.maxAge | ""
				_on: [
					if _o.spec.mirror != _|_ {"mirroring \(_o.spec.mirror.name)"},
					"on \(strings.Join(*_o.spec.subjects | [], ", "))",
				][0]
				message: [
					if len(_ready) == 0 {"Waiting for NACK to make the stream: check that the nats addon runs on this cluster"},
					for c in _ready if c.status == "False" {[if c.message != _|_ if c.message != "" {c.message}, c.reason][0]},
					for c in _ready if c.status != "True" {"Waiting for NACK to make the stream"},
					if !_current {"Waiting for NACK to take up the latest change"},
					"Stream \(_name) \(_on): \(*_o.spec.storage | "file"), \(_r) replica\([if _r != 1 {"s"}, ""][0])\([if _age != "" {", max age \(_age)"}, ""][0])",
				][0]
				"""#
			details: #"""
				import "strings"

				$o: context.output
				stream: *$o.spec.name | context.name
				subjects: strings.Join(*$o.spec.subjects | [], ", ")
				storage: *$o.spec.storage | "file"
				replicas: "\(*$o.spec.replicas | 1)"
				account: *$o.spec.account | ""
				"""#
		}
	}
}

template: {
	let Units = {
		"": 1, k: 1000, M: 1000000, G: 1000000000, T: 1000000000000, P: 1000000000000000, E: 1000000000000000000
		Ki: 1024, Mi: 1048576, Gi: 1073741824, Ti: 1099511627776, Pi: 1125899906842624, Ei: 1152921504606846976
	}
	let Bytes = "^([0-9]+)([KMGTPE]i|[kMGTPE])?$"

	errs: [
		if parameter.mirror == _|_ if len(*parameter.subjects | []) == 0 {"a stream needs subjects to take messages on, or a mirror to copy"},
		if parameter.mirror != _|_ if parameter.subjects != _|_ {"a mirror takes no subjects: it copies its stream's"},
	]

	output: {
		apiVersion: "jetstream.nats.io/v1beta2"
		kind:       "Stream"
		metadata: name: context.name
		spec: {
			name: *parameter.name | context.name
			if parameter.subjects != _|_ {subjects: parameter.subjects}
			if parameter.description != _|_ {description: parameter.description}
			storage:   parameter.storage
			replicas:  parameter.replicas
			retention: parameter.retention
			discard:   parameter.discard
			if parameter.maxAge != _|_ {maxAge: parameter.maxAge}
			if parameter.maxBytes != _|_ {
				let M = regexp.FindSubmatch(Bytes, parameter.maxBytes)
				maxBytes: strconv.Atoi(M[1]) * Units[M[2]]
			}
			if parameter.maxMsgs != _|_ {maxMsgs: parameter.maxMsgs}
			if parameter.maxMsgsPerSubject != _|_ {maxMsgsPerSubject: parameter.maxMsgsPerSubject}
			if parameter.duplicateWindow != _|_ {duplicateWindow: parameter.duplicateWindow}
			if parameter.compression != _|_ {compression: parameter.compression}
			if parameter.allowDirect != _|_ {allowDirect: parameter.allowDirect}
			if parameter.denyDelete != _|_ {denyDelete: parameter.denyDelete}
			if parameter.denyPurge != _|_ {denyPurge: parameter.denyPurge}
			if parameter.sources != _|_ {sources: parameter.sources}
			if parameter.mirror != _|_ {mirror: parameter.mirror}
			if parameter.account != _|_ {account: parameter.account}
			if parameter.servers != _|_ {servers: parameter.servers}
			preventDelete: parameter.keep
		}
	}

	parameter: {
		// +usage=The stream's name in NATS, which apps read from, such as ORDERS. No dots, spaces, * or >. Default: the component's name
		// +ui:label=Stream Name
		// +ui:placeholder=ORDERS
		name?: =~"^[^.*>\\s/\\\\]{1,255}$"
		// +usage=Subjects the stream takes messages on, with * for one token and > for the rest, such as orders.>
		// +ui:label=Subjects
		// +ui:placeholder=orders.>
		subjects?: [...=~"^[^\\s]+$"]
		// +usage=What the stream is for
		// +ui:advanced
		// +ui:label=Description
		description?: string
		// +usage=file: on the servers' volumes, kept across restarts. memory: faster, lost when a server restarts
		// +ui:label=Storage
		// +ui:optionLabel=file:File
		// +ui:optionLabel=memory:Memory
		storage: *"file" | "memory"
		// +usage=Copies of the stream, on as many servers: 3 or 5 need the addon's replicas at least that high
		// +ui:label=Replicas
		replicas: *1 | 3 | 5
		// +usage=limits: keep messages until a limit is reached. interest: until every consumer has them. workqueue: until one consumer acknowledges each
		// +ui:label=Retention
		// +ui:optionLabel=limits:Limits
		// +ui:optionLabel=interest:Interest
		// +ui:optionLabel=workqueue:Work queue
		retention: *"limits" | "interest" | "workqueue"
		// +usage=How long a message is kept, such as 72h. Default: for ever
		// +ui:label=Max Age
		// +ui:type=Duration
		maxAge?: =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
		// +usage=The most the stream holds, in whole bytes or with a suffix such as Mi or Gi. Default: no limit
		// +ui:label=Max Bytes
		// +ui:type=Memory
		maxBytes?: =~"^[0-9]+([KMGTPE]i|[kMGTPE])?$"
		// +usage=The most messages the stream holds. Default: no limit
		// +ui:label=Max Messages
		maxMsgs?: int & >=1
		// +usage=The most messages kept per subject, such as 1 for the latest value only. Default: no limit
		// +ui:label=Max Messages per Subject
		maxMsgsPerSubject?: int & >=1
		// +usage=At a limit, old drops the oldest messages; new refuses new ones
		// +ui:label=Discard
		// +ui:optionLabel=old:Oldest messages
		// +ui:optionLabel=new:New messages
		discard: *"old" | "new"
		// +usage=How long NATS remembers a message ID to drop a duplicate, such as 2m. Default: NATS's, 2 minutes
		// +ui:advanced
		// +ui:label=Duplicate Window
		// +ui:type=Duration
		duplicateWindow?: =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
		// +usage=s2 compresses messages on disk
		// +ui:advanced
		// +ui:label=Compression
		compression?: "s2" | "none"
		// +usage=Lets clients read a message straight from any replica
		// +ui:advanced
		// +ui:label=Allow Direct Get
		allowDirect?: bool
		// +usage=Refuses deleting single messages
		// +ui:advanced
		// +ui:label=Deny Delete
		denyDelete?: bool
		// +usage=Refuses purging the stream
		// +ui:advanced
		// +ui:label=Deny Purge
		denyPurge?: bool
		// +usage=Other streams whose messages this one also takes
		// +ui:advanced
		// +ui:label=Sources
		// +ui:rowKey=name
		// +ui:itemLabel=name
		sources?: [...{
			// +usage=The stream's name in NATS
			// +ui:label=Stream
			name: =~"^[^.*>\\s/\\\\]{1,255}$"
			// +usage=Only its messages on this subject
			// +ui:label=Filter Subject
			filterSubject?: =~"^[^\\s]+$"
		}]
		// +usage=A stream this one copies, in place of subjects
		// +ui:advanced
		// +ui:label=Mirror
		mirror?: {
			// +usage=The stream's name in NATS
			// +ui:label=Stream
			name: =~"^[^.*>\\s/\\\\]{1,255}$"
			// +usage=Only its messages on this subject
			// +ui:label=Filter Subject
			filterSubject?: =~"^[^\\s]+$"
		}
		// +usage=An account component's name in this namespace, whose credentials NACK connects with. Needed when the addon runs with auth
		// +ui:label=Account
		account?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=NATS servers to make the stream on, for a NATS that isn't the addon's, such as nats://nats.edge.svc:4222
		// +ui:advanced
		// +ui:label=Servers
		servers?: [...=~"^(nats|tls)://[^\\s]+$"]
		// +usage=Keep the stream, and every message in it, in NATS when the component or Application goes. Set false to delete it with them
		// +ui:label=Keep in NATS
		keep: *true | bool
	}
}
