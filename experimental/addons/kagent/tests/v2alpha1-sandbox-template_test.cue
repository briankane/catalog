import "vela/test"

_s2: {
	definition: "../crates/kagent/v2alpha1/definitions/sandbox-template"
	context: {name: "python", namespace: "team-a"}
}

_py: {
	image:            "ghcr.io/example/python-sandbox@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
	workerPool:       "workers"
	snapshotLocation: "s3://ate-snapshots/team-a/"
}

"a SandboxTemplate on a worker pool": test.#ComponentRender & _s2 & {
	parameter: _py
	expect: output: {
		apiVersion: "api.kagent.dev/v1alpha3"
		kind:       "SandboxTemplate"
		metadata: name: "python"
		spec: {
			workload: image: "ghcr.io/example/python-sandbox@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
			substrate: {workerPoolRef: name: "workers", snapshotPolicy: location: "s3://ate-snapshots/team-a/"}
		}
	}
}

"refuses an image not pinned by digest": test.#ComponentRender & _s2 & {
	parameter: {image: "ghcr.io/example/python-sandbox:latest", workerPool: "workers", snapshotLocation: "s3://x/"}
	expect: error: =~"image ghcr.io/example/python-sandbox:latest is not pinned by digest"
}

"refuses an env that looks like a credential": test.#ComponentRender & _s2 & {
	parameter: _py & {env: [{name: "OPENAI_API_KEY", value: "sk-x"}]}
	expect: error: =~"env OPENAI_API_KEY looks like a credential"
}

"takes a plain env whose name only contains a credential word": test.#ComponentRender & _s2 & {
	parameter: _py & {env: [{name: "MONKEY_MODE", value: "on"}]}
	expect: output: spec: env: [{name: "MONKEY_MODE", value: "on"}]
}

"ready": test.#ComponentStatus & _s2 & {
	parameter: _py
	observed: output: status: conditions: [{type: "Ready", status: "True"}]
	expect: {healthy: true, message: "Ready", details: {workerPool: "workers"}}
}

"preparing gives kagent's message": test.#ComponentStatus & _s2 & {
	parameter: _py
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "Preparing", message: "Waiting for the prepared sandbox snapshot"}]
	expect: {healthy: false, message: "Ready: Waiting for the prepared sandbox snapshot"}
}

"with an egress policy, healthy only once kagent applies it": test.#ComponentStatus & _s2 & {
	parameter: _py
	traits: [{definition: "../crates/kagent/v2alpha1/definitions/egress", parameter: destinations: [{origin: "https://pypi.org"}]}]
	observed: output: status: conditions: [{type: "Ready", status: "True"}, {type: "EgressPoliciesApplied", status: "False", reason: "EgressPolicyNotFound"}]
	expect: {healthy: false, message: "EgressPoliciesApplied: EgressPolicyNotFound"}
}
