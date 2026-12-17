package main

// The addon carries only its crate, which vela addon enable installs as the crate-vcluster component.
output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: components: []
}
