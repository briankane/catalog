"sandbox-template": {
	type:        "component"
	description: "A sandbox kagent 1.x prepares ahead, for agents to run code or tools in: a SandboxTemplate naming an image pinned by digest, the worker pool it runs on and where it snapshots."
	attributes: {
		workload: {
			definition: {
				apiVersion: "api.kagent.dev/v1alpha3"
				kind:       "SandboxTemplate"
			}
			type: "sandboxtemplates.api.kagent.dev"
		}
		status: {
			healthPolicy: #"""
				_conds: *context.output.status.conditions | []
				// Unhealthy while kagent has not yet seen the latest spec.
				_observed: [if context.output.status.observedGeneration != _|_ if context.output.metadata.generation != _|_ {context.output.status.observedGeneration >= context.output.metadata.generation}, true][0]
				_need: ["Ready", if context.output.spec.egressPolicyRefs != _|_ {"EgressPoliciesApplied"}]
				isHealth: _observed && len([for t in _need for c in _conds if c.type == t && c.status == "True" {c}]) == len(_need)
				"""#
			customStatus: #"""
				_conds: *context.output.status.conditions | []
				_down: [for t in ["EgressPoliciesApplied", "Ready"] for c in _conds if c.type == t && c.status != "True" {c}]
				message: [
					for c in _down if c.message != _|_ if c.message != "" {"\(c.type): \(c.message)"},
					for c in _down if c.reason != _|_ {"\(c.type): \(c.reason)"},
					for c in _conds if c.type == "Ready" && c.status == "True" {"Ready"},
					"Waiting for kagent",
				][0]
				"""#
			details: #"""
				image:      context.output.spec.workload.image
				workerPool: context.output.spec.substrate.workerPoolRef.name
				"""#
		}
	}
}

template: {
	// A SandboxTemplate's environment is literal values, stored in the CR: a credential would sit in the Application and the cluster.
	_secretLike: "(?i)(^|_)(api_?key|key|token|secret|password|passwd|credentials?)(_|$)"

	errs: [
		if parameter.image !~ "^[^[:space:]@]+@sha256:[a-f0-9]{64}$" {
			"image \(parameter.image) is not pinned by digest: give it as name@sha256:<digest>, so every sandbox runs the same bytes"
		},
		if parameter.env != _|_ for e in parameter.env if e.name =~ _secretLike {
			"env \(e.name) looks like a credential, and a SandboxTemplate's env is stored as written: give the sandbox the credential through the kagent/v2alpha1/egress trait, which injects it at the gateway"
		},
	]

	output: {
		apiVersion: "api.kagent.dev/v1alpha3"
		kind:       "SandboxTemplate"
		metadata: name: context.name
		spec: {
			workload: image: parameter.image
			substrate: {
				workerPoolRef: name:      parameter.workerPool
				snapshotPolicy: location: parameter.snapshotLocation
			}
			if parameter.env != _|_ {env: parameter.env}
		}
	}

	parameter: {
		// +usage=Image the sandbox runs, pinned by digest so every sandbox runs the same bytes: registry/name@sha256:<64 hex>
		// +ui:label=Image
		// +ui:placeholder=ghcr.io/example/sandbox@sha256:...
		image: string
		// +usage=The WorkerPool the sandbox runs on, in this namespace: an agent-substrate/v1alpha1/worker-pool component, or kagent-default in kagent's
		// +ui:label=Worker Pool
		workerPool: string
		// +usage=Where the prepared sandbox is snapshotted: a bucket path in the object store Agent Substrate uses
		// +ui:label=Snapshot Location
		// +ui:placeholder=s3://ate-snapshots/team-a/
		snapshotLocation: string & =~"^[^[:space:]]+$"
		// +usage=Plain settings for the sandbox, as environment variables. Never a credential: those go through the kagent/v2alpha1/egress trait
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
	}
}
