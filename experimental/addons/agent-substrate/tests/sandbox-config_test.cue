import "vela/test"

_config: {
	definition: "../crates/agent-substrate/v1alpha1/definitions/sandbox-config"
	context: name: "gvisor-pinned"
}

_sum: "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
_v1: _version & {name: "v1"}
_version: {name: string, assets: [{arch: "amd64", name: "gvisor", url: "gs://gvisor/releases/release/20261102.0/x86_64/gvisor.tar.zstd", sha256: _sum}, {arch: "arm64", name: "gvisor", url: "gs://gvisor/releases/release/20261102.0/aarch64/gvisor.tar.zstd", sha256: _sum}]}

"a cluster-wide config with assets keyed by architecture": test.#ComponentRender & _config & {
	parameter: {defaultVersion: "v1", versions: [_v1]}
	expect: output: {
		apiVersion: "ate.dev/v1"
		kind:       "SandboxConfig"
		metadata: name: "gvisor-pinned"
		spec: {
			sandboxClass:   "gvisor"
			defaultVersion: "v1"
			versions: [{
				name:  "v1"
				state: "Enabled"
				assets: {
					amd64: gvisor: {url: "gs://gvisor/releases/release/20261102.0/x86_64/gvisor.tar.zstd", sha256: _sum}
					arm64: gvisor: {url: "gs://gvisor/releases/release/20261102.0/aarch64/gvisor.tar.zstd", sha256: _sum}
				}
			}]
		}
	}
}

"classDefault marks it as its class's default": test.#ComponentRender & _config & {
	parameter: {class: "microvm", classDefault: true, defaultVersion: "v1", versions: [_v1]}
	expect: output: {
		metadata: annotations: "sandboxconfig.ate.dev/is-class-default": "true"
		spec: sandboxClass: "microvm"
	}
}

"refuses a default version that isn't listed, naming those that are": test.#ComponentRender & _config & {
	parameter: {defaultVersion: "v2", versions: [_v1]}
	expect: error: =~#"defaultVersion v2 is not one of the versions \(v1\)"#
}

"refuses a Disabled default version": test.#ComponentRender & _config & {
	parameter: {defaultVersion: "v1", versions: [_v1 & {state: "Disabled"}]}
	expect: error: =~"defaultVersion v1 is Disabled: enable it, or default to another version"
}

"refuses a version listed twice": test.#ComponentRender & _config & {
	parameter: {defaultVersion: "v1", versions: [_v1, _v1]}
	expect: error: =~"version v1 is listed twice"
}

"refuses a checksum that isn't SHA-256 hex": test.#ComponentRender & _config & {
	parameter: {defaultVersion: "v1", versions: [{name: "v1", assets: [{name: "gvisor", url: "gs://x/y", sha256: "abc"}]}]}
	expect: error: =~"sha256"
}

"reports its class and how many versions are enabled": test.#ComponentStatus & _config & {
	parameter: {defaultVersion: "v2", versions: [_v1 & {state: "Disabled"}, _version & {name: "v2"}]}
	expect: {healthy: true, message: "gvisor, default v2, 1 version enabled", details: {class: "gvisor", defaultVersion: "v2"}}
}
