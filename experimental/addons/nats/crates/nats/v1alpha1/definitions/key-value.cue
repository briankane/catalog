import (
	"regexp"
	"strconv"
)

"key-value": {
	type:        "component"
	alias:       "NATS Key-Value Store"
	description: "A JetStream key-value bucket on the addon's NATS, which NACK makes and keeps in step: how many values it keeps per key, for how long, and on how many servers. Kept in NATS when the Application goes, unless keep is false. Needs NACK in control-loop mode, as the addon runs it."
	attributes: {
		workload: {
			definition: {
				apiVersion: "jetstream.nats.io/v1beta2"
				kind:       "KeyValue"
			}
			type: "keyvalues.jetstream.nats.io"
		}
		status: {
			healthPolicy: #"""
				_s: *context.output.status | {}
				isHealth: len([for c in *_s.conditions | [] if c.type == "Ready" && c.status == "True" {c}]) > 0 && (*_s.observedGeneration | -1) == (*context.output.metadata.generation | 0)
				"""#
			customStatus: #"""
				_o: context.output
				_s: *_o.status | {}
				_ready: [for c in *_s.conditions | [] if c.type == "Ready" {c}]
				_current: (*_s.observedGeneration | -1) == (*_o.metadata.generation | 0)
				_r: *_o.spec.replicas | 1
				message: [
					if len(_ready) == 0 {"Waiting for NACK to make the bucket: check that the nats addon runs on this cluster, with NACK in control-loop mode"},
					for c in _ready if c.status == "False" {[if c.message != _|_ if c.message != "" {c.message}, c.reason][0]},
					for c in _ready if c.status != "True" {"Waiting for NACK to make the bucket"},
					if !_current {"Waiting for NACK to take up the latest change"},
					"Bucket \(*_o.spec.bucket | context.name), history \(*_o.spec.history | 1), \(*_o.spec.storage | "file"), \(_r) replica\([if _r != 1 {"s"}, ""][0])",
				][0]
				"""#
			details: #"""
				bucket: *context.output.spec.bucket | context.name
				account: *context.output.spec.account | ""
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

	output: {
		apiVersion: "jetstream.nats.io/v1beta2"
		kind:       "KeyValue"
		metadata: name: context.name
		spec: {
			bucket: *parameter.bucket | context.name
			if parameter.description != _|_ {description: parameter.description}
			history: parameter.history
			if parameter.ttl != _|_ {ttl: parameter.ttl}
			if parameter.maxBytes != _|_ {
				let M = regexp.FindSubmatch(Bytes, parameter.maxBytes)
				maxBytes: strconv.Atoi(M[1]) * Units[M[2]]
			}
			if parameter.maxValueSize != _|_ {
				let M = regexp.FindSubmatch(Bytes, parameter.maxValueSize)
				maxValueSize: strconv.Atoi(M[1]) * Units[M[2]]
			}
			storage:  parameter.storage
			replicas: parameter.replicas
			if parameter.compression != _|_ {compression: parameter.compression}
			if parameter.account != _|_ {account: parameter.account}
			if parameter.servers != _|_ {servers: parameter.servers}
			preventDelete: parameter.keep
		}
	}

	parameter: {
		// +usage=The bucket's name in NATS, in letters, digits, - and _. Default: the component's name
		// +ui:label=Bucket
		// +ui:placeholder=config
		bucket?: =~"^[a-zA-Z0-9_-]+$"
		// +usage=What the bucket is for
		// +ui:advanced
		// +ui:label=Description
		description?: string
		// +usage=How many values to keep per key, the latest and those before it, from 1 to 64
		// +ui:label=History
		history: *1 | int & >=1 & <=64
		// +usage=How long a value is kept, such as 24h. Default: for ever
		// +ui:label=TTL
		// +ui:type=Duration
		ttl?: =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
		// +usage=The most the bucket holds, in whole bytes or with a suffix such as Mi or Gi. Default: no limit
		// +ui:label=Max Bytes
		// +ui:type=Memory
		maxBytes?: =~"^[0-9]+([KMGTPE]i|[kMGTPE])?$"
		// +usage=The largest value, in whole bytes or with a suffix such as Ki or Mi. Default: the server's max payload, 1Mi
		// +ui:advanced
		// +ui:label=Max Value Size
		// +ui:type=Memory
		maxValueSize?: =~"^[0-9]+([KMGTPE]i|[kMGTPE])?$"
		// +usage=file: on the servers' volumes, kept across restarts. memory: faster, lost when a server restarts
		// +ui:label=Storage
		// +ui:optionLabel=file:File
		// +ui:optionLabel=memory:Memory
		storage: *"file" | "memory"
		// +usage=Copies of the bucket, on as many servers: 3 or 5 need the addon's replicas at least that high
		// +ui:label=Replicas
		replicas: *1 | 3 | 5
		// +usage=Compresses values on disk
		// +ui:advanced
		// +ui:label=Compression
		compression?: bool
		// +usage=An account component's name in this namespace, whose credentials NACK connects with. Needed when the addon runs with auth
		// +ui:label=Account
		account?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=NATS servers to make the bucket on, for a NATS that isn't the addon's, such as nats://nats.edge.svc:4222
		// +ui:advanced
		// +ui:label=Servers
		servers?: [...=~"^(nats|tls)://[^\\s]+$"]
		// +usage=Keep the bucket, and every value in it, in NATS when the component or Application goes. Set false to delete it with them
		// +ui:label=Keep in NATS
		keep: *true | bool
	}
}
