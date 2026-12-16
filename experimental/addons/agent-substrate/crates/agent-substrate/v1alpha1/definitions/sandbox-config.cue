import (
	"list"
	"strings"
)

"sandbox-config": {
	type:        "component"
	alias:       "Agent Sandbox Config"
	description: "A sandbox config for Agent Substrate: the runtime assets of one sandbox class (gVisor's runsc, or a microVM's kernel and firmware), in versions that worker pools resolve to. Cluster-wide. The addon's chart ships gvisor-default; write one for microVM, or to pin or mirror gVisor's."
	attributes: {
		workload: {
			definition: {
				apiVersion: "ate.dev/v1"
				kind:       "SandboxConfig"
			}
			type: "sandboxconfigs.ate.dev"
		}
		status: {
			healthPolicy: "isHealth: true"
			customStatus: #"""
				_enabled: [for v in context.output.spec.versions if (*v.state | "Enabled") == "Enabled" {v}]
				message: "\(context.output.spec.sandboxClass), default \(context.output.spec.defaultVersion), \(len(_enabled)) \([if len(_enabled) == 1 {"version"}, "versions"][0]) enabled"
				"""#
			details: #"""
				class: context.output.spec.sandboxClass
				defaultVersion: context.output.spec.defaultVersion
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "ate.dev/v1"
		kind:       "SandboxConfig"
		metadata: {
			name: context.name
			if parameter.classDefault {
				annotations: "sandboxconfig.ate.dev/is-class-default": "true"
			}
		}
		spec: {
			sandboxClass:   parameter.class
			defaultVersion: parameter.defaultVersion
			versions: [for v in parameter.versions {
				name:  v.name
				state: v.state
				assets: {
					for a in v.assets {
						(a.arch): (a.name): {url: a.url, sha256: a.sha256}
					}
				}
			}]
		}
	}

	let Names = [for v in parameter.versions {v.name}]
	let Enabled = [for v in parameter.versions if v.state == "Enabled" {v.name}]
	errs: [
		if !list.Contains(Names, parameter.defaultVersion) {
			"defaultVersion \(parameter.defaultVersion) is not one of the versions (\(strings.Join(Names, ", ")))"
		},
		if list.Contains(Names, parameter.defaultVersion) && !list.Contains(Enabled, parameter.defaultVersion) {
			"defaultVersion \(parameter.defaultVersion) is Disabled: enable it, or default to another version"
		},
		for i, v in parameter.versions for j, w in parameter.versions if j > i if v.name == w.name {
			"version \(v.name) is listed twice"
		},
	]

	parameter: {
		// +usage=The sandbox class these assets run: gvisor or microvm
		// +ui:label=Sandbox Class
		// +ui:optionLabel=gvisor:gVisor
		// +ui:optionLabel=microvm:microVM
		class: *"gvisor" | "microvm"
		// +usage=Make it the class's default, which worker pools that name no sandbox config resolve to. Only one config of a class should be
		// +ui:label=Class Default
		classDefault: *false | bool
		// +usage=The version new sandboxes run. It must be one of versions, and Enabled
		// +ui:label=Default Version
		// +ui:placeholder=v1
		defaultVersion: string
		// +usage=Versions of the runtime's assets. Sandboxes keep the version they started on until they restart, so leave an old version Enabled until none run on it
		// +ui:label=Versions
		// +ui:rowKey=name
		// +ui:itemLabel=name
		versions: [...{
			// +usage=The version's name, such as v1
			// +ui:label=Name
			name: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
			// +usage=Enabled for new sandboxes, or Disabled. Default: Enabled
			// +ui:label=State
			state: *"Enabled" | "Disabled"
			// +usage=The files atelet fetches for this version, one per architecture and asset
			// +ui:label=Assets
			// +ui:itemLabel=name
			assets: [...{
				// +usage=Node architecture, as Go names it
				// +ui:label=Architecture
				arch: *"amd64" | "arm64"
				// +usage=The asset's name, such as gvisor for gVisor's runsc archive
				// +ui:label=Name
				// +ui:placeholder=gvisor
				name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
				// +usage=Where to download it from, such as a gs:// or s3:// object atelet's object-store plugin can read
				// +ui:label=URL
				// +ui:placeholder=gs://gvisor/releases/release/20261102.0/x86_64/gvisor.tar.zstd
				url: =~"^[a-z0-9]+://"
				// +usage=The asset's SHA-256, in lower-case hex
				// +ui:label=SHA-256
				sha256: =~"^[a-f0-9]{64}$"
			}]
		}]
	}
}
