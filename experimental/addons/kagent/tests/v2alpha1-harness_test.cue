import "vela/test"

_h2: {
	definition: "../crates/kagent/v2alpha1/definitions/harness"
	context: {name: "runtime", namespace: "team-a"}
	parameter: {workerPool: "workers", snapshotLocation: "s3://ate-snapshots/team-a/"}
}

"a kagent runtime on a worker pool": test.#ComponentRender & _h2 & {
	expect: output: {
		apiVersion: "api.kagent.dev/v1alpha3"
		kind:       "Harness"
		metadata: name: "runtime"
		spec: {
			kagent: {}
			claude?: _|_
			substrate: {workerPoolRef: name: "workers", snapshotPolicy: location: "s3://ate-snapshots/team-a/"}
			env?: _|_
		}
	}
}

"a Claude Code runtime": test.#ComponentRender & _h2 & {
	parameter: runtime: "claude"
	expect: output: spec: {claude: {}, kagent?: _|_}
}

"memory and compaction for the kagent runtime, and plain settings": test.#ComponentRender & _h2 & {
	parameter: {
		memory: {model: "embedder", ttlDays: 30}
		compaction: {tokenThreshold: 100000, summarizer: "haiku"}
		env: [{name: "LOG_LEVEL", value: "debug"}]
	}
	expect: output: spec: {
		kagent: {
			memory: {modelConfigRef: name: "embedder", ttlDays: 30}
			compaction: {tokenThreshold: 100000, summarizer: modelConfigRef: name: "haiku"}
		}
		env: [{name: "LOG_LEVEL", value: "debug"}]
	}
}

"refuses an env that looks like a credential": test.#ComponentRender & _h2 & {
	parameter: env: [{name: "GITHUB_TOKEN", value: "ghp_x"}]
	expect: error: =~"env GITHUB_TOKEN looks like a credential"
}

"refuses memory on another runtime": test.#ComponentRender & _h2 & {
	parameter: {runtime: "codex", memory: model: "embedder"}
	expect: error: =~"memory applies to the kagent runtime, and the runtime is codex"
}

"refuses compaction on another runtime": test.#ComponentRender & _h2 & {
	parameter: {runtime: "claude", compaction: tokenThreshold: 1000}
	expect: error: =~"compaction applies to the kagent runtime, and the runtime is claude"
}

"healthy once applied, naming its runtime and pool": test.#ComponentStatus & _h2 & {
	expect: {healthy: true, message: "kagent runtime on pool workers", details: {workerPool: "workers", snapshotLocation: "s3://ate-snapshots/team-a/"}}
}
