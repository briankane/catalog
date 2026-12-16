harness: {
	type:        "component"
	description: "A runtime kagent 1.x agents run in: a Harness naming the agent runtime (kagent, Claude Code or Codex), the worker pool its sandboxes run on, and where they snapshot when idle."
	attributes: {
		workload: {
			definition: {
				apiVersion: "api.kagent.dev/v1alpha3"
				kind:       "Harness"
			}
			type: "harnesses.api.kagent.dev"
		}
		// A Harness has no status: the agents naming it report whether it works.
		status: {
			healthPolicy: "isHealth: true"
			customStatus: #"""
				_runtime: [for r in ["kagent", "claude", "codex"] if context.output.spec[r] != _|_ {r}, "unknown"][0]
				message: "\(_runtime) runtime on pool \(context.output.spec.substrate.workerPoolRef.name)"
				"""#
			details: #"""
				workerPool:       context.output.spec.substrate.workerPoolRef.name
				snapshotLocation: context.output.spec.substrate.snapshotPolicy.location
				"""#
		}
	}
}

template: {
	// A Harness's environment is literal values, stored in the CR: a credential would sit in the Application and the cluster.
	_secretLike: "(?i)(^|_)(api_?key|key|token|secret|password|passwd|credentials?)(_|$)"

	errs: [
		if parameter.env != _|_ for e in parameter.env if e.name =~ _secretLike {
			"env \(e.name) looks like a credential, and a Harness's env is stored as written: give the agent the credential through the kagent/v2alpha1/egress trait, which injects it at the gateway"
		},
		if parameter.memory != _|_ && parameter.runtime != "kagent" {"memory applies to the kagent runtime, and the runtime is \(parameter.runtime)"},
		if parameter.compaction != _|_ && parameter.runtime != "kagent" {"compaction applies to the kagent runtime, and the runtime is \(parameter.runtime)"},
	]

	output: {
		apiVersion: "api.kagent.dev/v1alpha3"
		kind:       "Harness"
		metadata: name: context.name
		spec: {
			(parameter.runtime): {
				if parameter.memory != _|_ {
					memory: {
						modelConfigRef: name: parameter.memory.model
						if parameter.memory.ttlDays != _|_ {ttlDays: parameter.memory.ttlDays}
					}
				}
				if parameter.compaction != _|_ {
					compaction: {
						for k in ["compactionInterval", "overlapSize", "tokenThreshold", "eventRetentionSize"] if parameter.compaction[k] != _|_ {(k): parameter.compaction[k]}
						if parameter.compaction.summarizer != _|_ {summarizer: modelConfigRef: name: parameter.compaction.summarizer}
					}
				}
			}
			substrate: {
				workerPoolRef: name:      parameter.workerPool
				snapshotPolicy: location: parameter.snapshotLocation
			}
			if parameter.env != _|_ {env: parameter.env}
		}
	}

	parameter: {
		// +usage=The agent runtime: kagent's own, Claude Code, or Codex
		// +ui:label=Runtime
		// +ui:optionLabel=kagent:kagent
		// +ui:optionLabel=claude:Claude Code
		// +ui:optionLabel=codex:Codex
		runtime: *"kagent" | "claude" | "codex"
		// +usage=The WorkerPool the agents' sandboxes run on, in this namespace: an agent-substrate/v1alpha1/worker-pool component, or kagent-default in kagent's
		// +ui:label=Worker Pool
		workerPool: string
		// +usage=Where idle agents are snapshotted: a bucket path in the object store Agent Substrate uses, such as s3://ate-snapshots/team-a/
		// +ui:label=Snapshot Location
		// +ui:placeholder=s3://ate-snapshots/team-a/
		snapshotLocation: string & =~"^[^[:space:]]+$"
		// +usage=Plain settings for the runtime, as environment variables. Never a credential: those go through the kagent/v2alpha1/egress trait
		// +ui:advanced
		// +ui:label=Env
		// +ui:rowKey=name
		env?: [...{
			// +usage=Variable name
			// +ui:label=Name
			name: string
			// +usage=Value, stored as written
			// +ui:label=Value
			value: string
		}]
		// +usage=Long-term memory for the kagent runtime, which needs kagent installed with memory on
		// +ui:advanced
		// +ui:label=Memory
		memory?: {
			// +usage=The kagent/v2alpha1/model that embeds memories, in this namespace
			// +ui:label=Model
			model: string
			// +usage=Days a memory is kept
			// +ui:label=TTL Days
			ttlDays?: int & >=1
		}
		// +usage=How the kagent runtime summarises a long session to stay within the model's context
		// +ui:advanced
		// +ui:label=Compaction
		compaction?: {
			// +usage=Compact after this many new events
			// +ui:label=Interval
			compactionInterval?: int & >=1
			// +usage=Events kept from the last compaction, for continuity
			// +ui:label=Overlap Size
			overlapSize?: int & >=0
			// +usage=Compact once the session reaches this many tokens
			// +ui:label=Token Threshold
			tokenThreshold?: int & >=1
			// +usage=Events kept after compaction
			// +ui:label=Event Retention Size
			eventRetentionSize?: int & >=0
			// +usage=The kagent/v2alpha1/model that writes the summaries, in this namespace. Default: the agent's own
			// +ui:label=Summarizer
			summarizer?: string
		}
	}
}
